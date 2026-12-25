#!/bin/sh
# 仅由 vm-test 放入一次性的 initramfs，拒绝在宿主运行。
set -eu
[ "${REGULUS_GUEST:-}" = 1 ] && [ "$0" = /test.sh ] && [ "$PPID" = 1 ] || exit 1
[ "$(uname -r)" = "$(cat /etc/release)" ]
pulse=/sys/kernel/regulus_frame/pulse_ms
ac=/sys/module/test_power/parameters/ac_online
latency() { od -An -td4 -N4 /dev/cpu_dma_latency | tr -d ' '; }
expect() {
    actual=$(latency)
    [ "$1" = "$actual" ] || { echo "预期 $1 微秒，实际 $actual 微秒"; exit 1; }
}
reject() {
    if echo "$1" > "$pulse" 2>/dev/null; then
        echo "错误放行 $1"
        exit 1
    fi
}

base=$(latency)
[ "$base" -gt 500 ]
insmod /regulus_frame.ko supply=missing
reject 180
expect "$base"
rmmod regulus_frame
echo "通过  供电设备缺失时拒绝请求"

insmod /test_power.ko usb_online=off
sleep .1
insmod /regulus_frame.ko supply=test_ac uid=1000
[ "$(stat -c '%u:%a' "$pulse")" = 1000:600 ]
reject 540
su tester -c "echo 540 > $pulse"
expect 500
su tester -c "echo 0 > $pulse"
expect "$base"
rmmod regulus_frame
[ ! -e "$pulse" ]
echo "通过  普通用户归属、拒绝其他身份、主动撤销与卸载"

insmod /regulus_frame.ko supply=test_ac
reject -1
reject 0x21c
reject 60000
expect "$base"
echo 180 > "$pulse"
expect 500
sleep .10
echo 540 > "$pulse"
echo 180 > "$pulse"
sleep .25
expect 500
sleep .35
expect "$base"
[ "$(cat "$pulse")" = 0 ]
echo "通过  非法时长、手势与窗口重叠、续期与自动超时"

echo 540 > "$pulse"
expect 500
echo -n off > "$ac"
sleep .10
expect "$base"
reject 180
echo -n on > "$ac"
sleep .10
expect "$base"
echo "通过  拔电撤销、电池供电拒绝、插电不自行激活"
sleep .3

# 单独保留一个更严格的 100 微秒请求，检查模块不能覆盖或清除它。
exec 3>/dev/cpu_dma_latency
printf '\144\000\000\000' >&3
expect 100
echo 540 > "$pulse"
expect 100
echo 0 > "$pulse"
expect 100
exec 3>&-
expect "$base"
echo "通过  其他 PM QoS 请求保持独立"
sleep .3

echo 540 > "$pulse"
sleep .4
echo 540 > "$pulse"
sleep .4
echo 540 > "$pulse"
expect 500
sleep .45
expect "$base"
reject 540
sleep .30
echo 540 > "$pulse"
expect 500
rmmod regulus_frame
expect "$base"
echo "通过  连续请求上限、冷却、恢复与活跃时卸载"

insmod /regulus_frame.ko supply=test_ac
echo 540 > "$pulse"
sleep .4
echo 0 > "$pulse"
echo 540 > "$pulse"
sleep .4
echo 0 > "$pulse"
echo 540 > "$pulse"
expect 500
sleep .45
expect "$base"
reject 540
rmmod regulus_frame
echo "通过  反复撤销后立即重发仍受原有时限约束"
