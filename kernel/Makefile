# 仅构建到项目的 .build，不写入 /lib/modules。
KERNEL ?= $(shell uname -r)
KDIR := /lib/modules/$(KERNEL)/build
OUT := $(abspath ../.build/kernel/$(KERNEL))

.PHONY: all test
all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) MO=$(OUT) CC=$(shell gcc -dumpmachine)-gcc W=1 modules
	@test "$$(modinfo -F vermagic $(OUT)/regulus_frame.ko | cut -d' ' -f1)" = "$(KERNEL)"

test: all
	@test "$(KERNEL)" = "$$(uname -r)"
	./vm-test
