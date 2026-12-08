#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <IOKit/ps/IOPowerSources.h>
#import <libproc.h>

static NSDictionary *rectInfo(CGRect rect) {
    return @{@"x": @(rect.origin.x), @"y": @(rect.origin.y),
             @"w": @(rect.size.width), @"h": @(rect.size.height)};
}

static NSDictionary *displayInfo(NSScreen *screen) {
    if (!screen) return @{};
    CGDirectDisplayID display = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    double hz = mode ? CGDisplayModeGetRefreshRate(mode) : 0;
    NSDictionary *result = @{@"id": @(display), @"name": screen.localizedName,
        @"main": @(CGDisplayIsMain(display)), @"frame": rectInfo(CGDisplayBounds(display)),
        @"scale": @(screen.backingScaleFactor),
        @"refresh_hz": @(hz > 0 ? hz : screen.maximumFramesPerSecond),
        @"potential_edr": @(screen.maximumPotentialExtendedDynamicRangeColorComponentValue),
        @"edr": @(screen.maximumExtendedDynamicRangeColorComponentValue)};
    if (mode) CGDisplayModeRelease(mode);
    return result;
}

static NSRunningApplication *runningApplication(pid_t pid) {
    return [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
}

char *bench_window(pid_t pid) {
    @autoreleasepool {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        NSArray *screens = NSScreen.screens;
        NSScreen *main = screens.firstObject;
        result[@"main_display"] = displayInfo(main);
        result[@"accessibility"] = @(AXIsProcessTrusted());
        result[@"thermal_state"] = @(NSProcessInfo.processInfo.thermalState);
        result[@"low_power_mode"] = @(NSProcessInfo.processInfo.lowPowerModeEnabled);
        CFTypeRef sources = IOPSCopyPowerSourcesInfo();
        if (sources) {
            CFStringRef source = IOPSGetProvidingPowerSourceType(sources);
            if (source) result[@"power_source"] = (__bridge NSString *)source;
            CFRelease(sources);
        }
        if (pid > 0) {
            NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
                kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
            double bestArea = 0;
            CGRect best = CGRectZero;
            for (NSDictionary *entry in windows) {
                if ([entry[(__bridge NSString *)kCGWindowOwnerPID] intValue] != pid ||
                    [entry[(__bridge NSString *)kCGWindowLayer] intValue] != 0 ||
                    [entry[(__bridge NSString *)kCGWindowAlpha] doubleValue] < 0.95) continue;
                CGRect bounds;
                if (!CGRectMakeWithDictionaryRepresentation(
                    (__bridge CFDictionaryRef)entry[(__bridge NSString *)kCGWindowBounds], &bounds)) continue;
                double area = bounds.size.width * bounds.size.height;
                if (area <= bestArea) continue;
                bestArea = area;
                best = bounds;
                result[@"number"] = entry[(__bridge NSString *)kCGWindowNumber];
                result[@"window"] = rectInfo(bounds);
            }
            if (bestArea > 0) {
                NSScreen *selected = nil;
                double overlap = 0;
                for (NSScreen *screen in screens) {
                    CGDirectDisplayID display = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
                    CGRect intersection = CGRectIntersection(CGDisplayBounds(display), best);
                    double area = intersection.size.width * intersection.size.height;
                    if (!CGRectIsNull(intersection) && area > overlap) {
                        overlap = area;
                        selected = screen;
                    }
                }
                result[@"display"] = displayInfo(selected);
                result[@"window_fraction_on_display"] = @(overlap / bestArea);
            }
        }
        NSData *json = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
        return strdup([[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] UTF8String]);
    }
}

int bench_arrange(pid_t pid, double x, double y, double width, double height) {
    @autoreleasepool {
        if (!AXIsProcessTrusted()) return -1;
        AXUIElementRef app = AXUIElementCreateApplication(pid);
        AXUIElementSetMessagingTimeout(app, 0.5);
        CFTypeRef value = NULL;
        AXError status = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &value);
        NSArray *windows = CFBridgingRelease(value);
        if (status == kAXErrorSuccess && windows.count > 0) {
            AXUIElementRef window = (__bridge AXUIElementRef)windows.firstObject;
            CGPoint position = CGPointMake(x, y);
            CGSize size = CGSizeMake(width, height);
            AXValueRef point = AXValueCreate(kAXValueCGPointType, &position);
            AXValueRef dimensions = AXValueCreate(kAXValueCGSizeType, &size);
            status = AXUIElementSetAttributeValue(window, kAXSizeAttribute, dimensions);
            if (status == kAXErrorSuccess)
                status = AXUIElementSetAttributeValue(window, kAXPositionAttribute, point);
            CFRelease(point);
            CFRelease(dimensions);
        } else if (status == kAXErrorSuccess) {
            status = kAXErrorNoValue;
        }
        CFRelease(app);
        return status;
    }
}

int bench_terminate(pid_t pid) {
    @autoreleasepool { return [runningApplication(pid) terminate]; }
}
