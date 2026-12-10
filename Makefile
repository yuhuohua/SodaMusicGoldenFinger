ARCHS := arm64
TARGET := iphone:clang:latest:13.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := SodaMusicTweak

# 汽水音乐注入插件（仅注入 com.soda.music，不在设置里显示）
SodaMusicTweak_FILES := Tweak.xm SMFloatingBall.m SMAutoTask.m SMScreenHelper.m SMTouchSimulator.m SMRuntimeState.m SMLog.m
SodaMusicTweak_FRAMEWORKS := UIKit Foundation CoreGraphics Vision
SodaMusicTweak_CFLAGS := -fobjc-arc -Wno-unused-parameter -Wno-unguarded-availability -Wno-deprecated-declarations -Wno-unused-function -I.
# Linux 上 GNU ld 不认 Mach-O，必须切到 lld；macOS（GitHub Actions）用系统默认 ld64
ifeq ($(shell uname -s),Linux)
SodaMusicTweak_LDFLAGS := -fuse-ld=lld
endif

# 正式版：-DSM_OFFICIAL_BUILD=1 → 不写日志
ifeq ($(SM_OFFICIAL),1)
SodaMusicTweak_CFLAGS += -DSM_OFFICIAL_BUILD=1
endif

# 巨魔版（TrollStore / TrollFools 注入）：把 install_name 改成 App 内 Frameworks 路径
ifeq ($(SM_TROLL),1)
SodaMusicTweak_LDFLAGS += -Wl,-install_name,@executable_path/Frameworks/SodaMusicTweak.dylib
endif

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 SodaMusic 2>/dev/null || true"
