#import "ScreenView.h"

typedef NS_ENUM(NSInteger, PlayerPanel) { PanelLibrary, PanelEditor, PanelEffects, PanelCount };

typedef NS_ENUM(NSInteger, PlayerNoticeStyle) {
    NoticeConfirmUpdate, NoticeProgress, NoticeComplete, NoticeMessage
};

// A panel lays out its controls for the available viewport and returns its document height.
@interface DockContent : FlippedView
@property CGFloat minimumWidth;
@property (nonatomic) BOOL lockedForUpdate;
@property (copy) CGFloat (^arrange)(NSSize viewport);
@property (copy) void (^onHide)(void);
- (void)relayout;
@property (strong, readonly) NSView *songActions;
- (void)installSongActionsWithTarget:(id)target save:(SEL)save export:(SEL)exportAction;
- (void)setSongActionsEnabled:(BOOL)enabled;
@end

@interface PlayerWorkspace : FlippedView
- (instancetype)initWithFrame:(NSRect)frame target:(id)target;
- (void)refreshTransport:(PlayerState *)state;
- (void)setSongActionsBusy:(BOOL)busy;
- (void)showNotice:(PlayerNoticeStyle)style title:(NSString *)title detail:(NSString *)detail
       actionTitle:(NSString *)actionTitle action:(void (^)(void))action
      dismissTitle:(NSString *)dismissTitle dismiss:(void (^)(void))dismiss;
- (void)setPlayerView:(ScreenView *)view pageSize:(NSSize)page;
- (void)showPanel:(PlayerPanel)index content:(DockContent *)content;
- (BOOL)isOpen:(PlayerPanel)index;
- (BOOL)containsResponder:(NSResponder *)responder inPanel:(PlayerPanel)index;
- (void)closePanels;
- (void)adjustZoom:(NSInteger)steps;
@end
