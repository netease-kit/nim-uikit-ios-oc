// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEP2PChatUserCache.h"
#import <NEChatKit/NEChatKit.h>

#import <NIMSDK/NIMSDK.h>

@interface NEP2PChatUserCache () <NEContactListener>
@property (nonatomic, strong) NSHashTable<id<NEP2PChatUserCacheListener>> *listeners;
/// 保护 listeners 读写：SDK 线程回调枚举监听者，UI 线程同时 add/removeListener。
@property (nonatomic, strong) NSRecursiveLock *listenerLock;
/// 保护 noUserCache：资料变更回调在 SDK 回调线程写，UI 与消息解析多线程同步读。
@property (nonatomic, strong) NSRecursiveLock *cacheLock;
@end

@implementation NEP2PChatUserCache

+ (NEP2PChatUserCache *)shared {
  static NEP2PChatUserCache *_shared = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    _shared = [[NEP2PChatUserCache alloc] initPrivate];
  });
  return _shared;
}

- (instancetype)initPrivate {
  self = [super init];
  if (self) {
    _noUserCache = [NSMutableDictionary dictionary];
    _listeners = [NSHashTable weakObjectsHashTable];
    _listenerLock = [NSRecursiveLock new];
    _cacheLock = [NSRecursiveLock new];
    [[ContactRepo shared] addContactListener:self];
  }
  return self;
}

- (void)dealloc {
  [[ContactRepo shared] removeContactListener:self];
}

#pragma mark - Listener Management

- (void)addListener:(id<NEP2PChatUserCacheListener>)listener {
  if (listener) {
    [self.listenerLock lock];
    [self.listeners addObject:listener];
    [self.listenerLock unlock];
  }
}

- (void)removeListener:(id<NEP2PChatUserCacheListener>)listener {
  if (listener) {
    [self.listenerLock lock];
    [self.listeners removeObject:listener];
    [self.listenerLock unlock];
  }
}

#pragma mark - Public

- (void)updateUserInfoWithUser:(V2NIMUser *)user {
  NSString *accid = user.accountId;
  if (!accid) return;

  [self.cacheLock lock];
  NEUserWithFriend *existing = self.noUserCache[accid];
  if (existing) {
    existing.user = user;
  }
  [self.cacheLock unlock];

  [self.listenerLock lock];
  NSArray<id<NEP2PChatUserCacheListener>> *listenerSnapshot = self.listeners.allObjects;
  [self.listenerLock unlock];
  for (id<NEP2PChatUserCacheListener> delegate in listenerSnapshot) {
    if ([delegate respondsToSelector:@selector(onUserInfoUpdate:)]) {
      [delegate onUserInfoUpdate:accid];
    }
  }
}

- (void)updateUserInfoWithFriend:(NEUserWithFriend *)user {
  NSString *accid = user.user.accountId;
  if (!accid) return;
  [self.cacheLock lock];
  self.noUserCache[accid] = user;
  [self.cacheLock unlock];
}

- (NEUserWithFriend *)getUserInfo:(NSString *)accountId {
  [self.cacheLock lock];
  NEUserWithFriend *user = self.noUserCache[accountId];
  [self.cacheLock unlock];
  return user;
}

- (void)removeUserInfo:(NSString *)accountId {
  [self.cacheLock lock];
  if (self.noUserCache[accountId]) {
    [self.noUserCache removeObjectForKey:accountId];
  }
  [self.cacheLock unlock];
}

- (void)removeAllUserInfo {
  [self.cacheLock lock];
  [self.noUserCache removeAllObjects];
  [self.cacheLock unlock];
}

- (NSString *)getShowName:(NSString *)userId {
  return [self getShowName:userId showAlias:YES];
}

- (NSString *)getShowName:(NSString *)userId showAlias:(BOOL)showAlias {
  NEUserWithFriend *user = [self getUserInfo:userId];
  if (user) {
    return [user showName:showAlias] ?: userId;
  }
  return userId;
}

#pragma mark - NEContactListener

- (void)onUserProfileChanged:(NSArray<V2NIMUser *> *)users {
  for (V2NIMUser *user in users) {
    NSString *accid = user.accountId;
    if (!accid) continue;

    [self.cacheLock lock];
    BOOL cached = self.noUserCache[accid] != nil;
    [self.cacheLock unlock];
    if (!cached) {
      [self updateUserInfoWithUser:user];
    }
  }
}

@end
