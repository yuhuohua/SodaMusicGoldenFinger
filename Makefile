ARCHS := arm64
TARGET := iphone:clang:latest:13.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := SodaMusicTweak

# 汽水音乐注入插件（仅注入 com.soda.music，不挂 SpringBoard）
SodaMusicTweak_FILES := Tweak.xm
SodaMusicTweak_FRAMEWORKS := UIKit Foundation
SodaMusicTweak_CFLAGS := -fobjc-arc -Wno-unused-parameter -Wno-unguarded-availability -Wno-deprecated-declarations -I.

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 SodaMusic 2>/dev/null || true"
