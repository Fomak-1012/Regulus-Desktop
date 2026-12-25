// SPDX-License-Identifier: GPL-2.0-only
/* Regulus on X1 Nano: bounded CPU idle latency requests for active frames. */
#include <linux/completion.h>
#include <linux/cred.h>
#include <linux/kobject.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/pm_qos.h>
#include <linux/power_supply.h>
#include <linux/suspend.h>
#include <linux/workqueue.h>

/* X1 Nano: C2 exits in 253 us, C3 in 1048 us. Leave C2 available. */
#define LATENCY_US 500
#define BURST_MS 1200
#define REST_MS 250
#define MIN_INTERVAL_MS 60

static unsigned int uid;
module_param(uid, uint, 0444);
MODULE_PARM_DESC(uid, "Desktop UID in the initial user namespace (default root)");
static char supply[32] = "AC";
module_param_string(supply, supply, sizeof(supply), 0444);
MODULE_PARM_DESC(supply, "Name of the mains power supply");

static struct kobject frame;
static DECLARE_COMPLETION(released);
static struct pm_qos_request request;
static DEFINE_MUTEX(lock);
static bool suspending;
static u64 expires, burst_end, restart_at;
static u64 next_gesture, next_window;
static void expire(struct work_struct *work);
static DECLARE_DELAYED_WORK(timeout, expire);

static u64 now_ms(void)
{
	return ktime_to_ms(ktime_get_boottime());
}

static void drop_request(void)
{
	lockdep_assert_held(&lock);
	if (!expires)
		return;
	cpu_latency_qos_remove_request(&request);
	/* Cancellation and short gaps must not reset the burst budget. */
	restart_at = now_ms() + REST_MS;
	expires = 0;
}

static void arm_timeout(u64 now)
{
	mod_delayed_work(system_percpu_wq, &timeout,
			 msecs_to_jiffies(expires - now) + 1);
}

/* A renewal can race with an expiry already waiting on the mutex. */
static void expire(struct work_struct *work)
{
	u64 now;

	guard(mutex)(&lock);
	now = now_ms();
	if (now >= expires)
		drop_request();
	else
		arm_timeout(now);
}

static bool on_mains(void)
{
	struct power_supply *ac = power_supply_get_by_name(supply);
	union power_supply_propval value;
	bool online;

	if (!ac)
		return false;
	online = ac->desc->type == POWER_SUPPLY_TYPE_MAINS &&
		!power_supply_get_property(ac, POWER_SUPPLY_PROP_ONLINE, &value) &&
		value.intval == 1;
	power_supply_put(ac);
	return online;
}

static ssize_t pulse_ms_store(struct kobject *kobj, struct kobj_attribute *attr,
			      const char *buf, size_t count)
{
	unsigned int ms;
	u64 now, *next;

	if (!uid_eq(current_euid(), make_kuid(&init_user_ns, uid)))
		return -EACCES;
	if (memchr(buf, '\0', count) || kstrtouint(buf, 10, &ms) ||
	    (ms != 0 && ms != 180 && ms != 540))
		return -EINVAL;

	guard(mutex)(&lock);
	if (!ms) {
		drop_request();
		return count;
	}
	if (suspending)
		return -EBUSY;
	now = now_ms();
	if (!expires && now >= restart_at)
		burst_end = 0;
	if (burst_end && now >= burst_end) {
		drop_request();
		return -EAGAIN;
	}
	/* Limit ACPI reads and QoS changes, including after explicit cancel. */
	if (expires >= now + ms)
		return count;
	next = ms == 180 ? &next_gesture : &next_window;
	if (now < *next)
		return -EAGAIN;
	*next = now + MIN_INTERVAL_MS;
	if (!on_mains()) {
		drop_request();
		return -ENOLINK;
	}
	now = now_ms();
	if (burst_end && now >= burst_end) {
		drop_request();
		return -EAGAIN;
	}
	if (!burst_end)
		burst_end = now + BURST_MS;
	if (!expires)
		cpu_latency_qos_add_request(&request, LATENCY_US);
	/* A simultaneous gesture must not shorten a window transition. */
	expires = min(burst_end, max(expires, now + ms));
	arm_timeout(now);
	return count;
}

static ssize_t pulse_ms_show(struct kobject *kobj, struct kobj_attribute *attr,
			     char *buf)
{
	u64 now;

	guard(mutex)(&lock);
	now = now_ms();
	return sysfs_emit(buf, "%llu\n", expires > now ? expires - now : 0);
}

static struct kobj_attribute pulse_ms = __ATTR(pulse_ms, 0600, pulse_ms_show, pulse_ms_store);

static int ac_changed(struct notifier_block *nb, unsigned long event, void *data)
{
	struct power_supply *ac = data;

	/* Invalidate on a change. A fresh request must recheck AC online. */
	if (event == PSY_EVENT_PROP_CHANGED && !strcmp(ac->desc->name, supply)) {
		guard(mutex)(&lock);
		drop_request();
	}
	return NOTIFY_OK;
}

static int sleep_changed(struct notifier_block *nb, unsigned long event, void *data)
{
	guard(mutex)(&lock);
	switch (event) {
	case PM_SUSPEND_PREPARE:
	case PM_HIBERNATION_PREPARE:
	case PM_RESTORE_PREPARE:
		suspending = true;
		drop_request();
		break;
	case PM_POST_SUSPEND:
	case PM_POST_HIBERNATION:
	case PM_POST_RESTORE:
		suspending = false;
	}
	return NOTIFY_OK;
}

static struct notifier_block ac_nb = { .notifier_call = ac_changed };
static struct notifier_block sleep_nb = { .notifier_call = sleep_changed };

static void frame_owner(const struct kobject *kobj, kuid_t *owner, kgid_t *group)
{
	*owner = make_kuid(&init_user_ns, uid);
}

static void frame_release(struct kobject *kobj)
{
	complete(&released);
}

static const struct kobj_type frame_type = {
	.release = frame_release,
	.get_ownership = frame_owner,
	.sysfs_ops = &kobj_sysfs_ops,
};

static int __init frame_init(void)
{
	int ret;

	if (!IS_ENABLED(CONFIG_CPU_IDLE) || !IS_ENABLED(CONFIG_PM_SLEEP))
		return -EOPNOTSUPP;
	if (!uid_valid(make_kuid(&init_user_ns, uid)) || !supply[0])
		return -EINVAL;
	ret = register_pm_notifier(&sleep_nb);
	if (ret)
		return ret;
	ret = power_supply_reg_notifier(&ac_nb);
	if (ret)
		goto unregister_pm;
	ret = kobject_init_and_add(&frame, &frame_type, kernel_kobj, "regulus_frame");
	if (!ret)
		ret = sysfs_create_file(&frame, &pulse_ms.attr);
	if (!ret)
		return 0;

	kobject_put(&frame);
	wait_for_completion(&released);
	power_supply_unreg_notifier(&ac_nb);
unregister_pm:
	unregister_pm_notifier(&sleep_nb);
	return ret;
}

static void __exit frame_exit(void)
{
	sysfs_remove_file(&frame, &pulse_ms.attr);
	power_supply_unreg_notifier(&ac_nb);
	unregister_pm_notifier(&sleep_nb);
	cancel_delayed_work_sync(&timeout);
	mutex_lock(&lock);
	drop_request();
	mutex_unlock(&lock);
	kobject_put(&frame);
	wait_for_completion(&released);
}

module_init(frame_init);
module_exit(frame_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Regulus transient desktop CPU idle latency requests");
