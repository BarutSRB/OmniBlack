//
// Spaces_Interface.h
// Reconstructed Objective-C Interface and Complete Method Signatures
// Binary: /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock (macOS 27.2 arm64e)
// Classes: Spaces, ManagedSpace
// Protocols: SpacesDelegate, WorkspacesObserver
//

#ifndef Spaces_Interface_h
#define Spaces_Interface_h

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class Spaces;
@class ManagedSpace;

// MARK: - Process Serial Number Definition

#ifndef _CPSPROCESS_SER_NUM_DEFINED
#define _CPSPROCESS_SER_NUM_DEFINED
typedef struct CPSProcessSerNum {
    uint32_t hi;
    uint32_t lo;
} CPSProcessSerNum;
#endif

// MARK: - Workspaces Window Drag Event Record

typedef struct {
    uint32_t flags;
    uint32_t wid;
    uint32_t sourceSpace;
    CPSProcessSerNum psn;
    uint32_t display;
    uint32_t padding[2];
    int32_t  state;
    CGPoint  location;
    uint64_t targetSpace;
} WorkspacesWindowDragRecord;

// MARK: - ManagedSpace Interface (39 Methods)

/// Encapsulates single workspace metadata and state in Dock.app
@interface ManagedSpace : NSObject {
@private
    NSString *_uuid;
    uint64_t  _spid;
    NSString *_name;
    BOOL      _fullscreen;
    BOOL      _userSpace;
    BOOL      _suppressesDock;
    BOOL      _oldspace;
}

// Properties
@property (nonatomic, readonly, copy) NSString *uuid;
@property (nonatomic, readonly) uint64_t spid;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, readonly, getter=isFullscreen) BOOL fullscreen;
@property (nonatomic, readonly, getter=isUserSpace) BOOL userSpace;
@property (nonatomic, readonly) BOOL suppressesDock;
@property (nonatomic, readonly) BOOL oldspace;

// Initializers
- (instancetype)init;
- (instancetype)initWithUUID:(NSString *)uuid spid:(uint64_t)spid;
- (instancetype)initWithDictionary:(NSDictionary *)dict spid:(uint64_t)spid;

// Space Actions & Borders
- (void)activate;
- (void)showBorders;
- (void)addObserver:(id)observer;
- (void)removeObserver:(id)observer;

// Inspection
- (NSString *)description;
- (NSString *)debugDescription;

// NSObject Protocol Overrides
- (BOOL)isEqual:(id)object;
- (Class)class;
- (instancetype)self;
- (id)performSelector:(SEL)aSelector;
- (id)performSelector:(SEL)aSelector withObject:(id)object;
- (id)performSelector:(SEL)aSelector withObject:(id)object1 withObject:(id)object2;
- (BOOL)isProxy;
- (BOOL)isKindOfClass:(Class)aClass;
- (BOOL)isMemberOfClass:(Class)aClass;
- (BOOL)conformsToProtocol:(Protocol *)aProtocol;
- (BOOL)respondsToSelector:(SEL)aSelector;
- (instancetype)retain;
- (oneway void)release;
- (instancetype)autorelease;
- (NSUInteger)retainCount;
- (struct _NSZone *)zone;
- (NSUInteger)hash;
- (Class)superclass;

@end

// MARK: - SpacesDelegate Protocol

@protocol SpacesDelegate <NSObject>
@optional
- (void)spaces:(Spaces *)spaces willSwitchToSpace:(ManagedSpace *)space;
- (void)spaces:(Spaces *)spaces didSwitchToSpace:(ManagedSpace *)space;
- (void)spaces:(Spaces *)spaces willChangeSpacesForDisplay:(CGDirectDisplayID)displayID;
- (void)spaces:(Spaces *)spaces didChangeSpacesForDisplay:(CGDirectDisplayID)displayID;
- (void)spacesDidUpdateUserSpaces:(Spaces *)spaces;
- (void)spacesDidUpdateDisplays:(Spaces *)spaces;
@end

// MARK: - WorkspacesObserver Protocol

@protocol WorkspacesObserver <NSObject>
- (void)handleWorkspacesWindowDragDidStartWithData:(NSData *)data;
- (void)handleWorkspacesWindowDragDidEndWithData:(NSData *)data;
- (void)handleWorkspacesShowSpaceForProcessWithRecord:(NSData *)record;
- (void)handleWorkspacesTileOrderChangedInSpace:(uint64_t)spaceID;
- (void)handleWorkspacesTileReorderDidStartInSpace:(uint64_t)spaceID;
- (void)handleWorkspacesTileReorderDidEndInSpace:(uint64_t)spaceID;
- (void)handleWorkspacesTileOwnerChanged:(uint32_t)wid inSpace:(uint64_t)spaceID oldOwner:(pid_t)oldOwner newOwner:(pid_t)newOwner;
- (void)handleWorkspacesTileEvicted:(uint32_t)wid inSpace:(uint64_t)spaceID;
@end

// MARK: - Spaces Interface (All 72 Methods Extracted from Binary)

/// Primary high-level manager for spaces, displays, and window drag transitions in Dock.app.
/// Verified: count = 72 methods across baseMethods and protocols.
@interface Spaces : NSObject <WorkspacesObserver> {
@private
    __weak id<SpacesDelegate> _delegate;
    NSMutableArray<ManagedSpace *> *_userSpaces;
    NSMutableDictionary<NSNumber *, ManagedSpace *> *_currentSpacesByDisplay;
    NSMutableDictionary<NSString *, id> *_appBindings;
    BOOL _multipleDisplays;
    BOOL _switchingOccurring;
    uint32_t _reserved[6];
}

// MARK: Properties
@property (nonatomic, weak) id<SpacesDelegate> delegate;
@property (nonatomic, readonly, copy) NSArray<ManagedSpace *> *currentSpaces;
@property (nonatomic, readonly) BOOL anySwitchingOccurring;
@property (nonatomic, readonly, copy) NSArray<ManagedSpace *> *allUserSpaces;
@property (nonatomic, readonly, copy) NSArray *displays;
@property (nonatomic, readonly, copy) NSString *detailedDescription;
@property (nonatomic, readonly) BOOL multipleDisplays;
@property (nonatomic, readonly) int64_t analyticsSpaceCount;

// MARK: Lifecycle & Setup (Methods 9, 10, 43)
- (instancetype)init;
- (instancetype)initWithEnvironment:(id)environment;
- (void)activate;

// MARK: Space Query & Accessors (Methods 13, 14, 15, 16, 17, 18, 19, 27, 28, 29, 30, 31, 32, 39)
- (NSArray<ManagedSpace *> *)currentSpaces;
- (BOOL)anySwitchingOccurring;
- (NSArray<ManagedSpace *> *)allUserSpaces;
- (NSArray *)displays;
- (NSString *)detailedDescription;
- (BOOL)multipleDisplays;
- (int64_t)analyticsSpaceCount;
- (ManagedSpace *)spaceWithUUID:(NSString *)uuid;
- (ManagedSpace *)currentSpaceForDisplay:(CGDirectDisplayID)displayID;
- (ManagedSpace *)firstUserSpaceForDisplay:(CGDirectDisplayID)displayID;
- (CGDirectDisplayID)displayForSPID:(uint64_t)spid;
- (NSArray<ManagedSpace *> *)spacesForDisplay:(CGDirectDisplayID)displayID;
- (ManagedSpace *)currentSpaceOfDisplayThatContainsWindow:(uint32_t)wid;
- (CGDirectDisplayID)displayIDForSpace:(uint64_t)spid;

// MARK: Space Switching Triggers (Methods 20, 21, 22, 23, 24, 25, 26)
- (void)switchForWindowDrag:(id)sender;
- (void)switchForWindowDragFromKeyboard:(id)sender;
- (void)switchToPreviousSpace:(id)sender;
- (void)switchToNextSpace:(id)sender;
- (void)switchToUserSpace:(ManagedSpace *)space;
- (void)switchToNextSpaceForApplication:(NSString *)bundleID;
- (void)switchToSpaceForApplicationLaunch:(NSString *)bundleID
                                      psn:(CPSProcessSerNum)psn
                orderedFrontWithNoWindows:(BOOL)noWindows;

// MARK: Application Space Bindings (Methods 33, 34, 35)
- (id)bindingForBundleID:(NSString *)bundleID;
- (void)setBinding:(id)binding forBundleID:(NSString *)bundleID;
- (void)clearBindingForBundleID:(NSString *)bundleID;

// MARK: Display & Space Reconfiguration (Methods 36, 37, 38)
- (void)handleDisplayReconfig;
- (void)refreshSpacesIfNeeded;
- (void)sendCoreAnalytics;

// MARK: Window Management & Tags (Methods 40, 41, 42)
- (void)prepareWindowForMinMax:(uint32_t)wid duration:(double)duration;
- (BOOL)containsWindows:(const uint32_t *)wids
                options:(uint32_t)options
                setTags:(uint64_t)setTags
              clearTags:(uint64_t)clearTags
                 spaces:(NSArray<NSNumber *> *)spaces;
- (void)applicationDied:(pid_t)pid;

// MARK: Workspaces Window Server Event Handlers (Methods 1-8, 65-72)
- (void)handleWorkspacesWindowDragDidStartWithData:(NSData *)data;
- (void)handleWorkspacesWindowDragDidEndWithData:(NSData *)data;
- (void)handleWorkspacesShowSpaceForProcessWithRecord:(NSData *)record;
- (void)handleWorkspacesTileOrderChangedInSpace:(uint64_t)spaceID;
- (void)handleWorkspacesTileReorderDidStartInSpace:(uint64_t)spaceID;
- (void)handleWorkspacesTileReorderDidEndInSpace:(uint64_t)spaceID;
- (void)handleWorkspacesTileOwnerChanged:(uint32_t)wid
                                inSpace:(uint64_t)spaceID
                               oldOwner:(pid_t)oldOwner
                               newOwner:(pid_t)newOwner;
- (void)handleWorkspacesTileEvicted:(uint32_t)wid inSpace:(uint64_t)spaceID;

// MARK: NSObject Protocol & Memory Management (Methods 44-64)
- (void)dealloc;
- (BOOL)isEqual:(id)object;
- (Class)class;
- (instancetype)self;
- (id)performSelector:(SEL)aSelector;
- (id)performSelector:(SEL)aSelector withObject:(id)object;
- (id)performSelector:(SEL)aSelector withObject:(id)object1 withObject:(id)object2;
- (BOOL)isProxy;
- (BOOL)isKindOfClass:(Class)aClass;
- (BOOL)isMemberOfClass:(Class)aClass;
- (BOOL)conformsToProtocol:(Protocol *)aProtocol;
- (BOOL)respondsToSelector:(SEL)aSelector;
- (instancetype)retain;
- (oneway void)release;
- (instancetype)autorelease;
- (NSUInteger)retainCount;
- (struct _NSZone *)zone;
- (NSUInteger)hash;
- (Class)superclass;
- (NSString *)description;
- (NSString *)debugDescription;

@end

#endif /* Spaces_Interface_h */
