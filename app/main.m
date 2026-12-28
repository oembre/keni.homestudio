// Keni Homestudio for iPhone. The app itself is the web part in docs/; this shell shows it, plays the music and records while recording
// (so that it keeps going when another app is in front), and saves files.
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <AVFoundation/AVFoundation.h>
#import <mach/mach_time.h>

static NSString *const kScheme = @"keni";
static double hostSeconds(uint64_t h) { return [AVAudioTime secondsForHostTime:h]; }
static NSURL *docs(void) { return [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject; }

@interface Shell : UIViewController <WKScriptMessageHandlerWithReply, WKURLSchemeHandler, WKUIDelegate, WKNavigationDelegate>
@property(nonatomic, strong) WKWebView *web;
- (void)take:(NSURL *)url;
@end

@implementation Shell {
  AVAudioEngine *_engine; AVAudioPlayerNode *_player; AVAudioPCMBuffer *_buf;
  NSMutableData *_play, *_mic; NSUInteger _ch; NSLock *_lock; NSMutableSet *_tasks;
  double _rate, _t0, _first, _outLat, _inLat; BOOL _on, _front; NSUInteger _frames;
  NSFileHandle *_file; NSURL *_fileURL; NSURL *_shared; NSString *_sharedName;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  _lock = [NSLock new]; _tasks = [NSMutableSet set]; _front = YES; _ch = 1;
  self.view.backgroundColor = [UIColor colorWithRed:0x24/255.0 green:0x27/255.0 blue:0x2B/255.0 alpha:1];
  [self session:NO];
  WKWebViewConfiguration *c = [WKWebViewConfiguration new];
  [c setURLSchemeHandler:self forURLScheme:kScheme];
  c.allowsInlineMediaPlayback = YES; c.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
  [c.userContentController addScriptMessageHandlerWithReply:self contentWorld:WKContentWorld.pageWorld name:@"kh"];
  NSString *boot = [NSString stringWithFormat:@"window.KHROUTE='%@';", [self route]];
  [c.userContentController addUserScript:[[WKUserScript alloc] initWithSource:boot injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
  _web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:c];
  _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  _web.UIDelegate = self; _web.navigationDelegate = self; _web.opaque = NO; _web.backgroundColor = self.view.backgroundColor;
  _web.scrollView.scrollEnabled = NO; _web.scrollView.bounces = NO; _web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  [self.view addSubview:_web];
  [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"keni://app/index.html"]]];
  NSNotificationCenter *n = NSNotificationCenter.defaultCenter;
  [n addObserver:self selector:@selector(routeChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
  [n addObserver:self selector:@selector(interrupted:) name:AVAudioSessionInterruptionNotification object:nil];
  [n addObserver:self selector:@selector(back:) name:UIApplicationDidEnterBackgroundNotification object:nil];
  [n addObserver:self selector:@selector(front:) name:UIApplicationWillEnterForegroundNotification object:nil];
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return UIRectEdgeBottom; }
- (void)js:(NSString *)s { [_web evaluateJavaScript:s completionHandler:nil]; }

// ---- the sound system
- (void)session:(BOOL)rec {
  AVAudioSession *s = AVAudioSession.sharedInstance; NSError *e = nil;
  if (rec) [s setCategory:AVAudioSessionCategoryPlayAndRecord mode:AVAudioSessionModeDefault options:AVAudioSessionCategoryOptionDefaultToSpeaker | AVAudioSessionCategoryOptionAllowBluetoothA2DP error:&e];
  else [s setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:&e];
  if (rec) { [s setPreferredSampleRate:48000 error:&e]; [s setPreferredIOBufferDuration:0.01 error:&e]; [s setActive:YES error:&e]; }
}
- (NSString *)route {
  NSString *r = @"speaker";
  for (AVAudioSessionPortDescription *p in AVAudioSession.sharedInstance.currentRoute.outputs) {
    NSString *t = p.portType;
    if ([t isEqualToString:AVAudioSessionPortBluetoothA2DP] || [t isEqualToString:AVAudioSessionPortBluetoothHFP] || [t isEqualToString:AVAudioSessionPortBluetoothLE]) r = @"bt";
    else if (![t isEqualToString:AVAudioSessionPortBuiltInSpeaker] && ![t isEqualToString:AVAudioSessionPortBuiltInReceiver]) r = @"wired";
  }
  return r;
}
- (void)routeChanged:(NSNotification *)n { dispatch_async(dispatch_get_main_queue(), ^{ [self js:[NSString stringWithFormat:@"window.khRoute&&khRoute('%@')", [self route]]]; }); }
- (void)interrupted:(NSNotification *)n {
  if ([n.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] != AVAudioSessionInterruptionTypeBegan) return;
  dispatch_async(dispatch_get_main_queue(), ^{ if (self->_on) [self js:@"window.onStopRec&&onStopRec()"]; });
}
- (void)back:(NSNotification *)n { _front = NO; [self js:@"window.onHide&&onHide()"]; }
- (void)front:(NSNotification *)n { _front = YES; }

- (NSDictionary *)start:(NSDictionary *)o {
  [self halt]; [self session:YES];
  AVAudioSession *s = AVAudioSession.sharedInstance; NSError *e = nil;
  _engine = [AVAudioEngine new]; _player = [AVAudioPlayerNode new];
  AVAudioInputNode *in = _engine.inputNode;
  if ([o[@"call"] boolValue]) { // the same echo canceller phone calls use
    if ([in setVoiceProcessingEnabled:YES error:&e]) in.voiceProcessingAGCEnabled = NO;
  }
  AVAudioFormat *pf = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:(AVAudioChannelCount)_ch];
  NSUInteger n = _play.length / 2 / _ch;
  if (n < 1) return @{@"err": @"no sound"};
  _buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:pf frameCapacity:(AVAudioFrameCount)n]; if (!_buf) return @{@"err": @"memory"};
  _buf.frameLength = (AVAudioFrameCount)n; const int16_t *src = _play.bytes;
  for (NSUInteger c = 0; c < _ch; c++) { float *d = _buf.floatChannelData[c]; for (NSUInteger i = 0; i < n; i++) d[i] = src[i * _ch + c] / 32767.f; }
  [_engine attachNode:_player]; [_engine connect:_player to:_engine.mainMixerNode format:pf]; _player.volume = [o[@"level"] floatValue];
  AVAudioFormat *f = [in outputFormatForBus:0];
  if (f.sampleRate <= 0 || f.channelCount < 1) return @{@"err": @"microphone"};
  _rate = f.sampleRate; _mic = [NSMutableData dataWithCapacity:(NSUInteger)(_rate * 2 * 60)]; _first = -1; _frames = 0; _on = YES;
  __weak Shell *me = self;
  [in installTapOnBus:0 bufferSize:4096 format:f block:^(AVAudioPCMBuffer *b, AVAudioTime *when) { [me heard:b when:when]; }];
  [_engine prepare];
  if (![_engine startAndReturnError:&e]) { NSString *m = e.localizedDescription ?: @"engine"; [self halt]; return @{@"err": m}; }
  if ([[self route] isEqualToString:@"speaker"]) [s overrideOutputAudioPort:AVAudioSessionPortOverrideSpeaker error:&e];
  // both sides are stamped with the same clock, so the take can be laid exactly under the music
  _outLat = s.outputLatency; _inLat = s.inputLatency;
  uint64_t at = mach_absolute_time() + [AVAudioTime hostTimeForSeconds:0.35]; _t0 = hostSeconds(at);
  [_player scheduleBuffer:_buf atTime:nil options:0 completionHandler:nil];
  [_player playAtTime:[AVAudioTime timeWithHostTime:at]];
  return nil;
}
- (void)heard:(AVAudioPCMBuffer *)b when:(AVAudioTime *)when {
  if (!_on || !b.floatChannelData) return;
  NSUInteger n = b.frameLength, st = b.stride; const float *x = b.floatChannelData[0];
  NSMutableData *d = [NSMutableData dataWithLength:n * 2]; int16_t *y = d.mutableBytes; NSMutableString *pk = [NSMutableString string]; float lo = 0, hi = 0;
  [_lock lock]; NSUInteger from = _frames; [_lock unlock];
  NSUInteger step = (NSUInteger)(2048 * _rate / 48000), index = from / step, cnt = 0;
  for (NSUInteger i = 0; i < n; i++) {
    float v = x[i * st]; if (v > 1) v = 1; if (v < -1) v = -1; y[i] = (int16_t)(v * 32767); if (v < lo) lo = v; if (v > hi) hi = v;
    if (++cnt == step || i + 1 == n) { [pk appendFormat:@"%.3f,%.3f,", lo, hi]; lo = hi = 0; cnt = 0; }
  }
  [_lock lock];
  if (_first < 0) _first = when.hostTimeValid ? hostSeconds(when.hostTime) : hostSeconds(mach_absolute_time()) - n / _rate;
  [_mic appendData:d]; _frames += n; BOOL full = _frames > _rate * 660;
  [_lock unlock];
  dispatch_async(dispatch_get_main_queue(), ^{
    if (!self->_on) return;
    if (full) { [self js:@"window.onStopRec&&onStopRec()"]; return; }
    if (self->_front) [self js:[NSString stringWithFormat:@"window.khTick&&khTick(%.4f,%lu,[%@])", hostSeconds(mach_absolute_time()) - self->_t0 - self->_outLat, (unsigned long)index, pk]];
  });
}
// how long after the first microphone sample the music's first sample was heard
- (double)a0 { return (_t0 + _outLat) - (_first - _inLat); }
- (void)halt {
  if (_engine) { [_engine.inputNode removeTapOnBus:0]; [_player stop]; [_engine stop]; }
  _on = NO; _engine = nil; _player = nil; _buf = nil;
}

// ---- requests from the page
- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m replyHandler:(void (^)(id _Nullable, NSString *_Nullable))reply {
  NSDictionary *o = m.body; if (![o isKindOfClass:NSDictionary.class]) { reply(nil, @"bad"); return; }
  NSString *cmd = o[@"cmd"];
  if ([cmd isEqualToString:@"mic"]) { [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL ok) { dispatch_async(dispatch_get_main_queue(), ^{ reply(@(ok), nil); }); }]; }
  else if ([cmd isEqualToString:@"playBegin"]) { _ch = [o[@"ch"] unsignedIntegerValue] == 2 ? 2 : 1; _play = [NSMutableData data]; reply(@YES, nil); }
  else if ([cmd isEqualToString:@"playChunk"]) { NSData *d = [[NSData alloc] initWithBase64EncodedString:o[@"d"] options:0]; if (d) [_play appendData:d]; reply(@(d != nil), nil); }
  else if ([cmd isEqualToString:@"recStart"]) {
    NSDictionary *bad = nil; @try { bad = [self start:o]; } @catch (NSException *x) { bad = @{@"err": x.reason ?: @"sound"}; }
    if (bad) { [self halt]; [self session:NO]; reply(bad, nil); return; }
    // answer once the microphone really delivers
    [self ready:reply tries:0];
  }
  else if ([cmd isEqualToString:@"recStop"]) {
    if (!_mic || _first < 0) { [self halt]; [self session:NO]; reply(@{@"err": @"no recording"}, nil); return; }
    double a = [self a0]; [self halt]; [self session:NO]; reply(@{@"sr": @(_rate), @"a0": @(a)}, nil);
  }
  else if ([cmd isEqualToString:@"recDone"]) { _mic = nil; reply(@YES, nil); }
  else if ([cmd isEqualToString:@"shared"]) { reply(_shared ? _sharedName : @"", nil); }
  else if ([cmd isEqualToString:@"saveBegin"]) {
    NSString *name = [[o[@"name"] description] stringByReplacingOccurrencesOfString:@"/" withString:@"-"], *base = name.stringByDeletingPathExtension, *ext = name.pathExtension; NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *u = [docs() URLByAppendingPathComponent:name]; for (int i = 1; [fm fileExistsAtPath:u.path]; i++) u = [docs() URLByAppendingPathComponent:[[NSString stringWithFormat:@"%@ (%d)", base, i] stringByAppendingPathExtension:ext]];
    BOOL ok = [fm createFileAtPath:u.path contents:nil attributes:nil]; _fileURL = u; _file = ok ? [NSFileHandle fileHandleForWritingToURL:u error:nil] : nil; reply(@(_file != nil), nil);
  }
  else if ([cmd isEqualToString:@"saveChunk"]) { NSData *d = [[NSData alloc] initWithBase64EncodedString:o[@"d"] options:0]; NSError *e = nil; BOOL ok = d && _file && [_file writeData:d error:&e]; if (!ok) { [_file closeAndReturnError:nil]; _file = nil; if (_fileURL) [NSFileManager.defaultManager removeItemAtURL:_fileURL error:nil]; } reply(@(ok), nil); }
  else if ([cmd isEqualToString:@"saveEnd"]) {
    BOOL ok = _file != nil; [_file closeAndReturnError:nil]; _file = nil;
    if (ok && [o[@"share"] boolValue]) { UIActivityViewController *v = [[UIActivityViewController alloc] initWithActivityItems:@[_fileURL] applicationActivities:nil]; v.popoverPresentationController.sourceView = self.view; v.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height - 60, 1, 1); [self presentViewController:v animated:YES completion:nil]; }
    BOOL hu = [NSLocale.preferredLanguages.firstObject hasPrefix:@"hu"]; reply(ok ? (hu ? @"Fájlok app / Keni Homestudio" : @"Files app / Keni Homestudio") : @NO, nil);
  }
  else reply(nil, @"unknown");
}
- (void)ready:(void (^)(id _Nullable, NSString *_Nullable))reply tries:(int)k {
  if (_first >= 0) { reply(@{@"t": @(hostSeconds(mach_absolute_time()) - _t0 - _outLat), @"a0": @([self a0])}, nil); return; }
  if (k > 60 || !_on) { [self halt]; [self session:NO]; reply(@{@"err": @"microphone"}, nil); return; }
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self ready:reply tries:k + 1]; });
}

// ---- the page's own files
- (void)webView:(WKWebView *)w startURLSchemeTask:(id<WKURLSchemeTask>)t {
  NSURL *u = t.request.URL; NSString *p = u.path.length > 1 ? [u.path substringFromIndex:1] : @"index.html"; NSData *d = nil;
  if ([p isEqualToString:@"rec.pcm"]) d = _mic;
  else if ([p isEqualToString:@"shared"]) { d = _shared ? [NSData dataWithContentsOfURL:_shared options:NSDataReadingMappedIfSafe error:nil] : nil; if (_shared) [NSFileManager.defaultManager removeItemAtURL:_shared error:nil]; _shared = nil; }
  else if (![p containsString:@".."]) d = [NSData dataWithContentsOfURL:[[NSBundle.mainBundle.resourceURL URLByAppendingPathComponent:@"docs"] URLByAppendingPathComponent:p] options:NSDataReadingMappedIfSafe error:nil];
  NSDictionary *types = @{@"html": @"text/html; charset=utf-8", @"js": @"text/javascript; charset=utf-8", @"css": @"text/css; charset=utf-8", @"wasm": @"application/wasm", @"woff2": @"font/woff2", @"png": @"image/png"};
  NSString *type = types[p.pathExtension.lowercaseString] ?: @"application/octet-stream";
  NSHTTPURLResponse *r = [[NSHTTPURLResponse alloc] initWithURL:u statusCode:d ? 200 : 404 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type": type, @"Content-Length": [NSString stringWithFormat:@"%lu", (unsigned long)d.length], @"Cache-Control": @"no-store"}];
  [t didReceiveResponse:r]; [t didReceiveData:d ?: [NSData data]]; [t didFinish];
}
- (void)webView:(WKWebView *)w stopURLSchemeTask:(id<WKURLSchemeTask>)t { }
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))done { done([a.request.URL.scheme isEqualToString:kScheme] ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel); }
// iOS may drop the page when memory is short: the song is saved, so just open it again
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)w { [self halt]; [w reload]; }

// a beat or a project opened from another app
- (void)take:(NSURL *)url {
  if (!url.isFileURL) return; BOOL a = [url startAccessingSecurityScopedResource];
  NSURL *to = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"shared.bin"]]; [NSFileManager.defaultManager removeItemAtURL:to error:nil];
  if ([NSFileManager.defaultManager copyItemAtURL:url toURL:to error:nil]) { _shared = to; _sharedName = url.lastPathComponent; [self js:@"window.HS&&window.onShared&&onShared()"]; }
  if (a) [url stopAccessingSecurityScopedResource];
}
@end

@interface Scene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation Scene
- (void)scene:(UIScene *)s willConnectToSession:(UISceneSession *)x options:(UISceneConnectionOptions *)o {
  self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)s]; Shell *v = [Shell new]; self.window.rootViewController = v; [self.window makeKeyAndVisible];
  UIOpenURLContext *c = o.URLContexts.anyObject; if (c) [v take:c.URL];
}
- (void)scene:(UIScene *)s openURLContexts:(NSSet<UIOpenURLContext *> *)k { UIOpenURLContext *c = k.anyObject; if (c) [(Shell *)self.window.rootViewController take:c.URL]; }
@end

@interface App : UIResponder <UIApplicationDelegate>
@end
@implementation App
- (UISceneConfiguration *)application:(UIApplication *)a configurationForConnectingSceneSession:(UISceneSession *)s options:(UISceneConnectionOptions *)o { UISceneConfiguration *c = [[UISceneConfiguration alloc] initWithName:@"main" sessionRole:s.role]; c.delegateClass = Scene.class; return c; }
@end

int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); } }
