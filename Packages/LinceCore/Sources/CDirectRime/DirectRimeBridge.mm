#import "DirectRimeBridge.h"
#include "../cpp/engine.h"
#include <rime_api.h>
#include <memory>
#include <string>
#include <vector>
#import <os/log.h>

static NSString *DRStringFromStd(const std::string &str) {
    if (str.empty()) return @"";
    NSString *result = [[NSString alloc] initWithBytes:str.data()
                                                length:str.size()
                                              encoding:NSUTF8StringEncoding];
    return result ?: @"";
}

static NSArray<NSString *> *DRArrayFromStd(const std::vector<std::string> &vec) {
    if (vec.empty()) return @[];
    NSMutableArray<NSString *> *arr = [NSMutableArray arrayWithCapacity:vec.size()];
    for (const auto &s : vec) {
        [arr addObject:DRStringFromStd(s)];
    }
    return arr;
}

static std::string DRStdFromString(NSString *str) {
    if (!str || str.length == 0) return {};
    const char *utf8 = str.UTF8String;
    return utf8 ? std::string(utf8) : std::string();
}

static std::vector<std::string> DRStdVectorFromArray(NSArray<NSString *> *arr) {
    std::vector<std::string> out;
    out.reserve(arr.count);
    for (NSString *s in arr) {
        out.push_back(DRStdFromString(s));
    }
    return out;
}

#ifdef DIRECT_RIME_HAS_LOG_HANDLER
static void DRWriteEngineLog(RimeLogLevel level, const char *message) noexcept {
    if (!message) return;
    static os_log_t logger = os_log_create("cn.llkeys.keys.rimelince", "librime");
    switch (level) {
        case RIME_LOG_INFO:
            os_log_info(logger, "%{public}s", message);
            break;
        case RIME_LOG_WARNING:
            os_log(logger, "WARN: %{public}s", message);
            break;
        case RIME_LOG_ERROR:
            os_log_error(logger, "%{public}s", message);
            break;
        case RIME_LOG_FATAL:
            os_log_fault(logger, "%{public}s", message);
            break;
        default:
            break;
    }
}
#endif

@implementation DRSnapshot

- (instancetype)initWithNative:(const direct_rime::Snapshot &)s {
    self = [super init];
    if (self) {
        _generation = s.generation;
        _revision = s.revision;
        _optionsRevision = s.optionsRevision;
        _tabsRevision = s.tabsRevision;
        _inputStatistics = s.inputStatistics;
        _handled = s.handled;
        _ascii = s.ascii;
        _lastPage = s.lastPage;
        _gate = static_cast<DRGate>(s.gate);
        _cursor = s.cursor;
        _page = s.page;
        _highlighted = s.highlighted;
        _commit = DRStringFromStd(s.commit);
        _preedit = DRStringFromStd(s.preedit);
        _schema = DRStringFromStd(s.schema);
        _schemaName = DRStringFromStd(s.schemaName);
        _preview = DRStringFromStd(s.preview);
        _candidates = DRArrayFromStd(s.candidates);
        _comments = DRArrayFromStd(s.comments);
        _tabs = DRArrayFromStd(s.tabs);
        _labels = DRArrayFromStd(s.labels);
        _strokeSequence = DRStringFromStd(s.strokeSequence);
        _strokeAvailable = s.strokeAvailable;
        _strokeTruncated = s.strokeTruncated;
        _strokeEpoch = s.strokeEpoch;
        _hostContextAllowed = s.hostContextAllowed;
        _hostContextPolicyRevision = s.hostContextPolicyRevision;
    }
    return self;
}

@end

@implementation DRRawInput

- (instancetype)initWithText:(NSString *)text caret:(int32_t)caret {
    self = [super init];
    if (self) {
        _text = [text copy];
        _caret = caret;
    }
    return self;
}

@end

@interface DirectRimeEngine () {
    std::unique_ptr<direct_rime::Engine> _engine;
}
@end

@implementation DirectRimeEngine

- (instancetype)init {
    self = [super init];
    if (self) {
        direct_rime::EngineLog log{};
#ifdef DIRECT_RIME_HAS_LOG_HANDLER
        log.setHandler = &RimeSetLogHandler;
        log.write = &DRWriteEngineLog;
#endif
        _engine = std::make_unique<direct_rime::Engine>(rime_get_api(), log);
    }
    return self;
}

- (void)dealloc {
    if (_engine) {
        try {
            _engine->stop();
        } catch (...) {
            // Never allow C++ exceptions (e.g., cross-thread owner check) to escape dealloc and terminate.
        }
    }
}

- (BOOL)startWithSharedDir:(NSString *)sharedDir
                   userDir:(NSString *)userDir
                   version:(NSString *)version
                 fullCheck:(BOOL)fullCheck
               minLogLevel:(int32_t)minLogLevel
                     error:(NSError * _Nullable * _Nullable)error {
    try {
        _engine->start(DRStdFromString(sharedDir),
                       DRStdFromString(userDir),
                       DRStdFromString(version),
                       fullCheck,
                       minLogLevel);
        return YES;
    } catch (const std::exception &e) {
        if (error) {
            *error = [NSError errorWithDomain:@"DirectRimeEngine"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: DRStringFromStd(e.what())}];
        }
        return NO;
    }
}

- (void)stop {
    if (!_engine) return;
    try {
        _engine->stop();
    } catch (...) {
    }
}

- (DRSnapshot *)beginWithGeneration:(int64_t)generation
                            program:(NSString *)program
                         noLearning:(BOOL)noLearning
                    reuseAcrossApps:(BOOL)reuseAcrossApps
                         resetAscii:(BOOL)resetAscii {
    try {
        auto snap = _engine->begin(generation, DRStdFromString(program), noLearning, reuseAcrossApps, resetAscii);
        return [[DRSnapshot alloc] initWithNative:snap];
    } catch (...) {
        return [[DRSnapshot alloc] init];
    }
}

- (DRSnapshot *)endWithGeneration:(int64_t)generation {
    try {
        auto snap = _engine->end(generation);
        return [[DRSnapshot alloc] initWithNative:snap];
    } catch (...) {
        return [[DRSnapshot alloc] init];
    }
}

- (DRSnapshot *)beginSettings {
    try {
        auto snap = _engine->beginSettings();
        return [[DRSnapshot alloc] initWithNative:snap];
    } catch (...) {
        return [[DRSnapshot alloc] init];
    }
}

- (void)endSettings {
    try {
        _engine->endSettings();
    } catch (...) {
    }
}

- (DRSnapshot *)keyWithGeneration:(int64_t)generation
                              sym:(int32_t)sym
                             mask:(int32_t)mask
                          release:(BOOL)isRelease
                       statistics:(BOOL)statistics {
    try {
        auto snap = _engine->key(generation, sym, mask, isRelease, statistics);
        return [[DRSnapshot alloc] initWithNative:snap];
    } catch (...) {
        return [[DRSnapshot alloc] init];
    }
}

- (DRSnapshot *)actionWithGeneration:(int64_t)generation
                            revision:(int64_t)revision
                              action:(DRAction)action
                               index:(int32_t)index
                               value:(NSString *)value
                          statistics:(BOOL)statistics {
    try {
        auto snap = _engine->action(generation, revision, static_cast<int>(action), index, DRStdFromString(value), statistics);
        return [[DRSnapshot alloc] initWithNative:snap];
    } catch (...) {
        return [[DRSnapshot alloc] init];
    }
}

- (nullable DRRawInput *)rawInputWithGeneration:(int64_t)generation
                                       revision:(int64_t)revision {
    try {
        auto raw = _engine->rawInput(generation, revision);
        if (!raw.has_value()) return nil;
        return [[DRRawInput alloc] initWithText:DRStringFromStd(raw->text) caret:raw->caret];
    } catch (...) {
        return nil;
    }
}

- (BOOL)deploy {
    try {
        return _engine->deploy();
    } catch (...) {
        return NO;
    }
}

- (BOOL)deploymentDegraded {
    try {
        return _engine->deploymentDegraded();
    } catch (...) {
        return YES;
    }
}

- (BOOL)deploymentSucceeded {
    try {
        return _engine->deploymentSucceeded();
    } catch (...) {
        return NO;
    }
}

- (NSArray<NSString *> *)schemas {
    try {
        return DRArrayFromStd(_engine->schemas());
    } catch (...) {
        return @[];
    }
}

- (NSArray<NSString *> *)schemaEntries {
    try {
        return DRArrayFromStd(_engine->schemaEntries());
    } catch (...) {
        return @[];
    }
}

- (NSArray<NSString *> *)options {
    try {
        return DRArrayFromStd(_engine->options());
    } catch (...) {
        return @[];
    }
}

- (NSString *)currentSchema {
    try {
        return DRStringFromStd(_engine->currentSchema());
    } catch (...) {
        return @"";
    }
}

- (BOOL)selectSchemas:(NSArray<NSString *> *)schemaIds {
    try {
        return _engine->selectSchemas(DRStdVectorFromArray(schemaIds));
    } catch (...) {
        return NO;
    }
}

- (BOOL)sync {
    try {
        return _engine->sync();
    } catch (...) {
        return NO;
    }
}

- (BOOL)restoreUserDictionary:(NSString *)snapshotPath {
    try {
        return _engine->restoreUserDictionary(DRStdFromString(snapshotPath));
    } catch (...) {
        return NO;
    }
}

- (NSArray<NSString *> *)restoreUserDictionaries:(NSArray<NSString *> *)snapshotPaths {
    try {
        return DRArrayFromStd(_engine->restoreUserDictionaries(DRStdVectorFromArray(snapshotPaths)));
    } catch (...) {
        return snapshotPaths ?: @[];
    }
}

- (NSString *)syncDir {
    try {
        return DRStringFromStd(_engine->syncDir());
    } catch (...) {
        return @"";
    }
}

- (NSArray<NSString *> *)candidatesWithGeneration:(int64_t)generation
                                           offset:(int32_t)offset
                                            limit:(int32_t)limit {
    try {
        return DRArrayFromStd(_engine->candidates(generation, offset, limit));
    } catch (...) {
        return @[];
    }
}

- (void)configurePredictionLearningWithGeneration:(int64_t)generation session:(NSString *)session {
    try {
        _engine->configurePredictionLearning(generation, DRStdFromString(session));
    } catch (...) {
    }
}

- (NSString *)predictionLearningEventWithGeneration:(int64_t)generation {
    try {
        return DRStringFromStd(_engine->predictionLearningEvent(generation));
    } catch (...) {
        return @"";
    }
}

- (void)acknowledgePredictionLearningWithGeneration:(int64_t)generation
                                              token:(NSString *)token
                                           accepted:(BOOL)accepted {
    try {
        _engine->acknowledgePredictionLearning(generation, DRStdFromString(token), accepted);
    } catch (...) {
    }
}

- (void)resetPredictionLearningWithGeneration:(int64_t)generation {
    try {
        _engine->resetPredictionLearning(generation);
    } catch (...) {
    }
}

- (BOOL)clearPredictionLearningWithGeneration:(int64_t)generation {
    try {
        return _engine->clearPredictionLearning(generation);
    } catch (...) {
        return NO;
    }
}

@end
