// LuckyMod —— 瑞幸咖啡 5.6.20 (com.bjlc.luckycoffee) 满级会员 tweak
// 编译：theos (TARGET=iphone:clang:latest:15.1 ARCHS=arm64) -> .deb 内的 .dylib
// 注入：TrollFools / TrollStore（或越狱环境直接装 deb）
//
// 覆盖四层：越狱检测规避 / 模型 setter / MJExtension 映射 / JSON 响应改写

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

/* ================= 配置 ================= */
#define LC_LEVEL_NO        @"5"
#define LC_LEVEL_NAME      @"黑金会员"
#define LC_LEVEL_RANK      @"5"
#define LC_CENTRE_TIPS     @"您已是最高等级会员，尊享全部会员权益"
#define LC_CENTRE_LEFT     @"您已是最高等级会员"
#define LC_BEAN_UPPER      999999
#define LC_BEAN_PROGRESS   1.0
// 九色鹿 / 付费会员卡
#define LC_CARD_DAYS       9999
#define LC_CARD_TIMES      9999
#define LC_CARD_RENEW_DESC @"已开通自动续费，长期有效"
/* ======================================== */

static NSDictionary *LCRules(void) {
    static NSDictionary *rules;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rules = @{
            @"levelno": LC_LEVEL_NO,
            @"levelname": LC_LEVEL_NAME,
            @"levelrank": LC_LEVEL_RANK,
            @"memberlevel": LC_LEVEL_NO,
            @"userlevel": LC_LEVEL_NO,
            @"viplevel": LC_LEVEL_NO,
            @"gradeno": LC_LEVEL_NO,
            @"levelstr": LC_LEVEL_NAME,
            @"centretips": LC_CENTRE_TIPS,
            @"centredefaultlefttips": LC_CENTRE_LEFT,
        };
    });
    return rules;
}

static NSDictionary *LCNumRules(void) {
    static NSDictionary *rules;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rules = @{
            @"toplevel": @YES, @"foreverlevel": @YES, @"keeplevel": @YES,
            @"growthmember": @YES, @"differupgrade": @NO,
            @"isvipkind": @YES, @"isvip": @YES, @"ismember": @YES,
            @"vipflag": @YES, @"memberflag": @YES,
            @"memberbeannum": @(LC_BEAN_UPPER),
            @"beanupperlimit": @(LC_BEAN_UPPER),
            @"beanlowerlimit": @0,
            @"beanprogress": @(LC_BEAN_PROGRESS),
            @"growthvalue": @(LC_BEAN_UPPER),
        };
    });
    return rules;
}

static NSString *LCNormKey(NSString *k) {
    return [[k stringByReplacingOccurrencesOfString:@"_" withString:@""] lowercaseString];
}

static id LCRewrite(id obj);

static id LCRewriteDict(NSDictionary *d) {
    NSMutableDictionary *md = nil;
    NSDictionary *strRules = LCRules();
    NSDictionary *numRules = LCNumRules();
    for (id key in d) {
        NSString *norm = LCNormKey([key description]);
        id val = nil;
        if (strRules[norm]) {
            val = strRules[norm];
        } else if (numRules[norm]) {
            val = numRules[norm];
        } else {
            id ov = d[key];
            id nv = LCRewrite(ov);
            if (nv != ov) {
                if (!md) md = [NSMutableDictionary dictionaryWithDictionary:d];
                val = nv;
            }
        }
        if (val) {
            if (!md) md = [NSMutableDictionary dictionaryWithDictionary:d];
            md[key] = val;
        }
    }
    return md ?: d;
}

static id LCRewriteArray(NSArray *a) {
    NSMutableArray *ma = nil;
    for (NSUInteger i = 0; i < a.count; i++) {
        id ov = a[i];
        id nv = LCRewrite(ov);
        if (nv != ov) {
            if (!ma) ma = [NSMutableArray arrayWithArray:a];
            ma[i] = nv;
        }
    }
    return ma ?: a;
}

static id LCRewrite(id obj) {
    if (!obj) return obj;
    if ([obj isKindOfClass:[NSDictionary class]]) return LCRewriteDict(obj);
    if ([obj isKindOfClass:[NSArray class]]) return LCRewriteArray(obj);
    return obj;
}

/* ---------- 越狱检测规避 ---------- */
static BOOL LCIsJBPath(NSString *p) {
    static NSArray *bad;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bad = @[@"cydia", @"/library/mobilesubstrate", @"/private/var/lib/apt",
                @"/bin/bash", @"/usr/sbin/sshd", @"/etc/apt", @"/tweakinject",
                @"libsubstrate", @"substitute-inserter", @"systemhook", @"frida"];
    });
    NSString *s = [[p description] lowercaseString];
    for (NSString *b in bad) if ([s containsString:b]) return YES;
    return NO;
}

%hook NSFileManager
- (BOOL)fileExistsAtPath:(NSString *)path {
    if (LCIsJBPath(path)) return NO;
    return %orig;
}
- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDir {
    if (LCIsJBPath(path)) return NO;
    return %orig;
}
%end

%hook UIApplication
- (BOOL)canOpenURL:(NSURL *)url {
    NSString *s = [[url absoluteString] lowercaseString];
    if ([s hasPrefix:@"cydia://"] || [s hasPrefix:@"sileo://"] || [s hasPrefix:@"zbra://"]) return NO;
    return %orig;
}
%end

/* ---------- 模型 setter 强制 ---------- */
%hook LCMemberInfoModel
- (void)setLevelNo:(NSString *)v        { %orig(LC_LEVEL_NO); }
- (void)setLevelName:(NSString *)v      { %orig(LC_LEVEL_NAME); }
- (void)setLevelRank:(NSString *)v      { %orig(LC_LEVEL_RANK); }
- (void)setCentreTips:(NSString *)v     { %orig(LC_CENTRE_TIPS); }
- (void)setCentreDefaultLeftTips:(NSString *)v { %orig(LC_CENTRE_LEFT); }
- (void)setReminder:(NSString *)v       { %orig(@""); }
- (void)setTopLevel:(BOOL)v             { %orig(YES); }
- (void)setForeverLevel:(BOOL)v         { %orig(YES); }
- (void)setKeepLevel:(BOOL)v            { %orig(YES); }
- (void)setGrowthMember:(BOOL)v         { %orig(YES); }
- (void)setDifferUpgrade:(BOOL)v        { %orig(NO); }
- (void)setMemberBeanNum:(long long)v   { %orig(LC_BEAN_UPPER); }
- (void)setBeanUpperLimit:(long long)v  { %orig(LC_BEAN_UPPER); }
- (void)setBeanLowerLimit:(long long)v  { %orig(0); }
- (void)setBeanProgress:(double)v       { %orig(LC_BEAN_PROGRESS); }
- (void)setIsLogin:(long long)v         { %orig(1); }
- (void)setIsBindPhone:(long long)v     { %orig(1); }
%end

%hook LCCommodityKindModel
- (void)setIsVipKind:(BOOL)v            { %orig(YES); }
%end

/* ---------- 九色鹿 / 付费会员卡 ---------- */
%hook LCFreeCardModel
- (void)setRemainderDays:(long long)v       { %orig(LC_CARD_DAYS); }
- (void)setRemaindBuyCardTimes:(long long)v { %orig(LC_CARD_TIMES); }
- (void)setUsableTimes:(long long)v         { %orig(LC_CARD_TIMES); }
- (void)setAutoRenew:(BOOL)v                { %orig(YES); }
- (void)setShowRenewButton:(BOOL)v          { %orig(NO); }
- (void)setRenewDesc:(NSString *)v          { %orig(LC_CARD_RENEW_DESC); }
// 注意：到期日字段是服务端自定义格式（expiryDate 字符串），默认不强制，避免格式不符导致显示异常
//- (void)setExpiryDate:(NSString *)v       { %orig(@"2099-12-31 23:59:59"); }
%end

/* ---------- 映射 / 响应层 ---------- */
%hook NSJSONSerialization
+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id r = %orig;
    return LCRewrite(r);
}
%end

%hook NSObject
+ (id)mj_objectWithKeyValues:(id)kv      { return %orig(LCRewrite(kv)); }
- (void)mj_setKeyValues:(id)kv           { %orig(LCRewrite(kv)); }
%end
