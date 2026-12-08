// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "ConversationDeduplicationHelper.h"

@interface ConversationDeduplicationHelper ()
/// 保护去重集合：登录状态回调在 NIMSDK 回调线程执行 clearCache，
/// 去重判断在消息处理线程执行，并发读写 NSMutableSet 会导致数据竞争。
@property (nonatomic, strong) NSRecursiveLock *lock;
@end

@implementation ConversationDeduplicationHelper

+ (ConversationDeduplicationHelper *)instance {
  static ConversationDeduplicationHelper *instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    instance = [[ConversationDeduplicationHelper alloc] initPrivate];
  });
  return instance;
}

- (instancetype)initPrivate {
  self = [super init];
  if (self) {
    _limit = 100;
    _revokeMessageIds = [NSMutableSet set];
    _lock = [NSRecursiveLock new];
    [IMKitClient.instance addLoginListener:self];
  }
  return self;
}

- (void)dealloc {
  [IMKitClient.instance removeLoginListener:self];
}

- (void)onLoginStatus:(V2NIMLoginStatus)status {
  if (status == V2NIM_LOGIN_STATUS_LOGOUT) {
    [self clearCache];
  }
}

- (void)onKickedOffline:(V2NIMKickedOfflineDetail *)detail {
  [self clearCache];
}

- (void)clearCache {
  [self.lock lock];
  [self.revokeMessageIds removeAllObjects];
  [self.lock unlock];
}

- (BOOL)isRevokeMessageSaved:(NSString *)messageId {
  [self.lock lock];
  if ([self.revokeMessageIds containsObject:messageId]) {
    [self.lock unlock];
    return YES;
  }
  if ((NSInteger)self.revokeMessageIds.count > self.limit) {
    [self.revokeMessageIds removeAllObjects];
  }
  [self.revokeMessageIds addObject:messageId];
  [self.lock unlock];
  return NO;
}

@end
