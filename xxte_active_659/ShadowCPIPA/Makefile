TARGET := iphone:clang:latest:14.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ShadowCP
ShadowCP_FILES = main.m
ShadowCP_FRAMEWORKS = UIKit Foundation
ShadowCP_CFLAGS = -fobjc-arc
ShadowCP_CODESIGN_FLAGS = -SEntitlements.plist
ShadowCP_INSTALL_PATH = /Applications

include $(THEOS_MAKE_PATH)/application.mk
