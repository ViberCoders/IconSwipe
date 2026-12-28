ARCHS ?= arm64
TARGET := iphone:clang:16.5:15.0
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = IconSwipePrefs
IconSwipePrefs_FILES = ISRootController.m
IconSwipePrefs_INSTALL_PATH = /Library/PreferenceBundles
IconSwipePrefs_FRAMEWORKS = UIKit
IconSwipePrefs_PRIVATE_FRAMEWORKS = Preferences
IconSwipePrefs_LDFLAGS = -framework CoreServices
IconSwipePrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
