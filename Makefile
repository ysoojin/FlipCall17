ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:17.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard InCallService
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = FlipCall17
FlipCall17_FILES = Tweak.m
FlipCall17_CFLAGS = -fobjc-arc
FlipCall17_FRAMEWORKS = Foundation UIKit CoreMotion
include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += flipcall17prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
