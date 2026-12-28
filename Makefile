TARGET := iphone:clang:16.5:15.0
# arm64 only: a Linux compiler emits the old arm64e format. On a Mac: make package ARCHS="arm64 arm64e"
ARCHS ?= arm64
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = IconSwipe IconSwipeRC
IconSwipe_FILES = Tweak.x
IconSwipeRC_FILES = RCIcons.x
IconSwipeRC_CFLAGS = -fobjc-arc
IconSwipe_CFLAGS = -fobjc-arc
IconSwipe_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
