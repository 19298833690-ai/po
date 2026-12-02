TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Po

Po_FILES = Tweak.xm
Po_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore
Po_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
