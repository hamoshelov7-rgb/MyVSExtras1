TARGET := iphone:clang:latest:15.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES = VideoStar

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MyVSExtras

MyVSExtras_FILES = Tweak.xm HamoCCViewController.m HamoGlitchViewController.m HamoTextViewController.m HamoHDViewController.m
MyVSExtras_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-error
MyVSExtras_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore CoreImage CoreMedia CoreVideo Metal AVFoundation Photos PhotosUI UniformTypeIdentifiers

include $(THEOS_MAKE_PATH)/tweak.mk
