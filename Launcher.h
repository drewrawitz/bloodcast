#import "Calculator.h"
#import "DeveloperTools.h"
#import "AppIndex.h"
#import "AudioDevices.h"
#import "SystemPanes.h"
#import "EmojiPicker.h"
#import "Ports.h"
#import "Settings.h"
#import "Toast.h"
#import "AppConfig.h"
#import "Clipboard.h"
#import <Carbon/Carbon.h>
#import <sys/file.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

extern uint64_t bc_port_query(const char *, size_t);
extern uint64_t bc_emoji_shortcode(const char *, size_t);
extern uint64_t bc_interval(const char *, size_t, const char *, size_t, const char *, size_t);
extern uint64_t bc_edge(uint64_t, uint64_t);
extern uint64_t bc_rank(const char *, size_t, const char *, size_t);
extern uint64_t bc_duration(const char *, size_t);
extern bool bc_calculate(const char *, size_t, double *, size_t);

@interface ResultsTable : NSTableView
@property(copy) NSMenu *(^contextMenu)(NSInteger);
@end

@interface Panel : NSPanel
@property(copy) BOOL (^handleShortcut)(NSEvent *);
@end

@interface Entry : NSObject
@property(copy) NSString *title, *detail, *symbol, *key;
@property NSURL *url, *file;
@property NSRunningApplication *running;
@property(copy) NSString *matchSource;
@property uint64_t baseScore;
- (NSURL *)locationURL;
- (NSString *)identity;
@property(copy) NSString *appID;
@property NSImage *thumbnail;
@property Clip *clip;
@property TCPListener *listener;
@property AudioDevice *device;
@property(copy) NSString *replacement;
@property BOOL privateSnippet;
@property(copy) void (^action)(void);
@property uint64_t score;
@property BOOL keepOpen;
@end

typedef NS_ENUM(NSInteger, LauncherPage) {
    LauncherHome, LauncherClipboard, LauncherSnippets, LauncherProject, LauncherEmoji, LauncherPorts, LauncherAudio, LauncherFiles, LauncherRunning
};

@interface Launcher : NSObject <NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDelegate,
                               NSTableViewDataSource, NSWindowDelegate>
@property Panel *panel;
@property NSTextField *search, *footer, *hint, *empty;
@property ResultsTable *table;
@property EmojiPicker *emoji;
@property NSString *activeUUID;
@property NSMutableArray *navigation;
@property NSArray<Entry *> *runningApps;
@property NSMetadataQuery *fileQuery;
@property NSString *fileTerm;
@property NSArray<NSURL *> *fileHits;
@property BOOL fileFailed;
@property NSTimer *alarm;
@property NSDate *deadline;
@property NSTimeInterval pausedSeconds;
@property BOOL editingTimer, invalidInterval;
@property Project *portScope;
@property NSArray<TCPListener *> *listeners;
@property NSObject *portRequest, *audioRequest;
@property NSArray<AudioDevice *> *devices;
@property BOOL loadingAudio;
@property NSString *audioDirection;
@property BOOL scanning, confirmingStop;
@property AppConfig *config;
@property AppIndex *index;
@property NSStatusItem *status;
@property NSArray<Entry *> *apps, *rows;
@property ClipboardHistory *history;
@property NSTimer *poll, *caffeineTimer, *countdown, *clockRefresh;
@property NSInteger change;
@property LauncherPage page;
@property NSArray<Project *> *projects;
@property Project *project;
@property NSView *preview;
@property IOPMAssertionID assertion;
@property pid_t target;
@property Settings *settings;
@property NSArray<NSTextField *> *units;
@property NSImageView *cup;
- (void)refresh;
- (void)refreshKeepingSelection;
- (void)updateHint;
- (void)closePreview;
- (void)copyText:(NSString *)text concealed:(BOOL)concealed paste:(BOOL)paste;
- (Entry *)selectedEntry;
- (void)selectRow:(NSInteger)row;
- (void)updateTooltip;
- (void)toggle;
- (void)showHistory;
@end


NSString *fold(NSString *s);
Entry *entry(NSString *title, NSString *detail, NSString *symbol, void (^action)(void));
NSTextField *label(NSRect frame, CGFloat size, NSFontWeight weight, NSColor *color);
void alert(NSString *title, NSString *info);

@interface Launcher (Ports)
- (Entry *)portsEntry:(Project *)scope;
- (void)leavePorts;
- (void)scanPortsAfterStopping:(TCPListener *)target force:(BOOL)force;
- (void)addListeners:(NSMutableArray<Entry *> *)results query:(NSString *)query exact:(int)port;
- (void)inspectListener:(TCPListener *)listener;
- (NSMenu *)listenerMenu:(TCPListener *)listener;
@end

@interface Launcher (Timers)
- (void)stopAwake;
- (void)awake:(uint64_t)seconds;
- (void)updateCountdown;
- (void)addCaffeinateCommands:(NSMutableArray<Entry *> *)items;
- (void)resetInterval;
- (void)addTimerResults:(NSMutableArray<Entry *> *)results;
- (void)addAlarmControls:(NSMutableArray<Entry *> *)items;
- (void)startTimer:(uint64_t)seconds;
- (void)cancelTimer;
- (BOOL)hasTimer;
- (void)updateTimerDisplay;
- (void)addDurationShortcut:(NSString *)query results:(NSMutableArray<Entry *> *)results;
@end

@interface Launcher (Audio)
- (Entry *)audioEntry:(NSString *)title direction:(NSString *)direction;
- (void)leaveAudio;
- (void)loadAudio;
- (void)addAudioDevices:(NSMutableArray<Entry *> *)results query:(NSString *)query;
@end

@interface Launcher (Search)
- (BOOL)claimedQuery:(NSString *)query;
- (void)addQuicklinkMatches:(NSMutableArray<Entry *> *)results query:(NSString *)query excluding:(NSURL *)exact;
- (void)addSystemPanes:(NSMutableArray<Entry *> *)results query:(NSString *)query;
- (void)addCommands:(Project *)project results:(NSMutableArray<Entry *> *)results query:(NSString *)query;
- (void)addProjects:(NSMutableArray<Entry *> *)results query:(NSString *)query;
- (NSString *)inlineEmojiQuery:(NSString *)query;
@end
Entry *quicklinkEntry(NSURL *url, NSString *alias);

@interface Launcher (Apps)
- (void)openLocation:(Entry *)item;
- (void)openApplication:(Entry *)app;
- (void)revealLocation:(Entry *)app;
- (NSMenu *)locationMenu:(Entry *)result;
- (void)observeApplications;
- (void)syncRunningApps;
- (void)rankApps:(NSArray<Entry *> *)apps query:(NSString *)query results:(NSMutableArray<Entry *> *)results;
@end
NSArray<Entry *> *applications(void);

@interface Launcher (Navigation)
- (void)showPage:(LauncherPage)page;
- (void)goBack;
@end

@interface Launcher (Files)
- (void)leaveFiles;
- (void)addFolders:(NSMutableArray<Entry *> *)results query:(NSString *)query;
- (void)addFiles:(NSMutableArray<Entry *> *)results query:(NSString *)query;
- (void)openFile:(Entry *)item;
@end
