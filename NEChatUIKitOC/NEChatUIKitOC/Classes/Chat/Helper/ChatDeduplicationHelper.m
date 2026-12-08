// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "ChatDeduplicationHelper.h"

#import <NIMSDK/NIMSDK.h>
#import <NEChatKit/NEChatKit.h>

@interface ChatDeduplicationHelper ()
/// 保护去重集合：登录状态回调在 NIMSDK 回调线程执行 clearCache，
/// 去重判断在消息处理线程执行，并发读写 NSMutableSet 会导致数据竞争。
@property (nonatomic, strong) NSRecursiveLock *lock;

- (BOOL)isMessageSendedLocked:(NSString *)messageId;
- (BOOL)isBlackTipSendedLocked:(NSString *)messageId;
- (BOOL)isRecordAudioSendedLocked:(NSString *)path;
- (BOOL)isRevokeMessageSavedLocked:(NSString *)messageId;
@end

@implementation ChatDeduplicationHelper

+ (ChatDeduplicationHelper *)instance {
  static ChatDeduplicationHelper *_instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    _instance = [[ChatDeduplicationHelper alloc] initPrivate];
  });
  return _instance;
}

- (instancetype)initPrivate {
  self = [super init];
  if (self) {
    _limit = 100;
    _blackListMessageIds = [NSMutableSet set];
    _recordAudioMessagePaths = [NSMutableSet set];
    _sendingMessageIds = [NSMutableSet set];
    _revokeMessageIds = [NSMutableSet set];
    _lock = [NSRecursiveLock new];
    [[IMKitClient instance] addLoginListener:self];
  }
  return self;
}

- (void)dealloc {
  [[IMKitClient instance] removeLoginListener:self];
}

#pragma mark - NEIMKitClientListener

- (void)onLoginStatus:(V2NIMLoginStatus)status {
  if (status == V2NIM_LOGIN_STATUS_LOGOUT) {
    [self clearCache];
  }
}

- (void)onKickedOffline:(V2NIMKickedOfflineDetail *)detail {
  [self clearCache];
}

#pragma mark - Public

- (void)clearCache {
  [self.lock lock];
  [self.blackListMessageIds removeAllObjects];
  [self.recordAudioMessagePaths removeAllObjects];
  [self.revokeMessageIds removeAllObjects];
  [self.lock unlock];
}

- (BOOL)isMessageSended:(NSString *)messageId {
  [self.lock lock];
  BOOL sended = [self isMessageSendedLocked:messageId];
  [self.lock unlock];
  return sended;
}

- (BOOL)isMessageSendedLocked:(NSString *)messageId {
  if ([self.sendingMessageIds containsObject:messageId]) {
    return YES;
  }
  if ((NSInteger)self.sendingMessageIds.count > self.limit) {
    [self.sendingMessageIds removeAllObjects];
  }
  [self.sendingMessageIds addObject:messageId];
  return NO;
}

- (BOOL)isBlackTipSended:(NSString *)messageId {
  [self.lock lock];
  BOOL sended = [self isBlackTipSendedLocked:messageId];
  [self.lock unlock];
  return sended;
}

- (BOOL)isBlackTipSendedLocked:(NSString *)messageId {
  if ([self.blackListMessageIds containsObject:messageId]) {
    return YES;
  }
  if ((NSInteger)self.blackListMessageIds.count > self.limit) {
    [self.blackListMessageIds removeAllObjects];
  }
  [self.blackListMessageIds addObject:messageId];
  return NO;
}

- (void)removeBlackTipSendedId:(NSString *)messageId {
  if (!messageId) {
    return;
  }
  [self.lock lock];
  if ([self.blackListMessageIds containsObject:messageId]) {
    [self.blackListMessageIds removeObject:messageId];
  }
  [self.lock unlock];
}

- (BOOL)isRecordAudioSended:(NSString *)path {
  [self.lock lock];
  BOOL sended = [self isRecordAudioSendedLocked:path];
  [self.lock unlock];
  return sended;
}

- (BOOL)isRecordAudioSendedLocked:(NSString *)path {
  if ([self.recordAudioMessagePaths containsObject:path]) {
    return YES;
  }
  if ((NSInteger)self.recordAudioMessagePaths.count > self.limit) {
    [self.recordAudioMessagePaths removeAllObjects];
  }
  return NO;
}

- (BOOL)isRevokeMessageSaved:(NSString *)messageId {
  [self.lock lock];
  BOOL saved = [self isRevokeMessageSavedLocked:messageId];
  [self.lock unlock];
  return saved;
}

- (BOOL)isRevokeMessageSavedLocked:(NSString *)messageId {
  if ([self.revokeMessageIds containsObject:messageId]) {
    return YES;
  }
  if ((NSInteger)self.revokeMessageIds.count > self.limit) {
    [self.revokeMessageIds removeAllObjects];
  }
  [self.revokeMessageIds addObject:messageId];
  return NO;
}

@end
