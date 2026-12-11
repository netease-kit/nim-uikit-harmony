/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import {
  ChatKitClient,
  isLocalTeamCreateInviteMessage,
  shouldCollapseTeamCreateInviteNotifications
} from '@nimkit/chatkit';
import { V2NIMMessageAIStatus, V2NIMMessagePin } from '@nimsdk/base';
import { V2NIMMessage, V2NIMMessageSendingState } from '@nimsdk/base/src/main/ets/nim/sdk/V2NIMMessageService';
import { NIMMessageInfo } from '../model/NIMMessageInfo';
import { IsReceiveMsg, IsReceiveMsgOperation } from './IsReceiveMsg';

@ObservedV2
export class ChatInfo {
  @Trace conversationName: string | undefined = undefined;
  @Trace onlineState: boolean = false
  @Trace msgList: MessageDataSource = new MessageDataSource();
  @Trace downloadProgressMap: Map<string, number> = new Map();
  @Trace isReceiveMsg: IsReceiveMsg = new IsReceiveMsg(false);
  @Trace scrollIndex: number = -1; // 是否需要滚动到指定位置
  @Trace scrollIndexAlignStart: boolean = false; // 是否从消息头部对齐
  msgMap: Map<string, NIMMessageInfo> = new Map();
  @Trace msgPinMap: Map<string, V2NIMMessagePin> = new Map();
  conversationId: string = '';
  targetId: string = '';
  // 语音转文字结果缓存：clientId -> voiceToText
  // 用于从历史记录/标记列表页面回来时恢复转文字结果
  voiceToTextCache: Map<string, string> = new Map();

  constructor(conversationId: string) {
    this.conversationId = conversationId;
    this.targetId = ChatKitClient.nim.conversationIdUtil.parseConversationTargetId(conversationId)
  }

  setConversationId(conversationId: string) {
    this.conversationId = conversationId;
    this.targetId = ChatKitClient.nim.conversationIdUtil.parseConversationTargetId(conversationId)
  }

  /**
   * 中间态，正在处理中接收到的消息（包括 ADD/DELETE）
   * @param receiveMsg False 为关闭
   * @param messages 具体消息
   * @param operation 默认 ADD
   */
  setReceiveMsg(receiveMsg: boolean, messages?: V2NIMMessage[], operation?: IsReceiveMsgOperation) {
    this.isReceiveMsg = new IsReceiveMsg(receiveMsg, messages, operation)
  }

  setScrollIndex(index: number, alignStart: boolean = false) {
    this.scrollIndexAlignStart = alignStart
    this.scrollIndex = index
  }

  getConversationName(): string {
    return '';
  };

  getMessageDisplaySenderId(message: V2NIMMessage): string {
    const aiAccountId = message.aiConfig?.accountId
    if (message.aiConfig?.aiStatus === V2NIMMessageAIStatus.V2NIM_MESSAGE_AI_STATUS_RESPONSE && aiAccountId) {
      return aiAccountId
    }
    return message.senderId
  }

  getAccountId(param?: string | V2NIMMessage): string {
    if (param === undefined) {
      return ''
    }
    if ((param as V2NIMMessage).senderId) {
      return this.getMessageDisplaySenderId(param as V2NIMMessage)
    }
    return param as string
  }

  getChatUserAvatarUrl(param?: string | V2NIMMessage): string {
    return '';
  };

  getChatUserAvatarName(param?: string | V2NIMMessage): string {
    return this.getAccountId(param)
  };

  getChatUserShowName(param?: string | V2NIMMessage, alias: boolean = true, teamNick: boolean = true): string {
    return this.getAccountId(param)
  };

  getCurrentUserShowName(): string {
    return this.targetId;
  };

  getCurrentUserAvatarUrl(message?: V2NIMMessage): string {
    return '';
  };

  getCurrentUserAvatarName(): string {
    return this.targetId;
  };

  updateMessageStatus(message: V2NIMMessage): boolean {
    if (message.sendingState === V2NIMMessageSendingState.V2NIM_MESSAGE_SENDING_STATE_SENDING) {
      return false
    }
    let targetMessage =
      this.msgList.getMessageList().find(msg => msg.message.messageClientId === message.messageClientId);
    if (targetMessage !== undefined) {
      targetMessage.updateMessageStatus(message)
      // 如果是消息 message crateTime 》 lastMessage crateTime 需要调整消息位置
      this.moveMessage(message)
      return true
    } else {
      this.insertMessage(message)
      return false
    }
  }

  addPinMessage(pinMsg: V2NIMMessagePin[]) {
    pinMsg.forEach(pin => {
      this.msgPinMap.set(pin.messageRefer.messageClientId, pin)
      this.msgMap.get(pin.messageRefer.messageClientId)?.setPinMessage(pin)
    })
  }

  resetPinMessage(pinMsg: V2NIMMessagePin[]) {
    this.msgPinMap.clear()
    this.msgList.messageData.forEach(msg => {
      msg.setPinMessage(undefined)
    })
    pinMsg.forEach(pin => {
      this.msgPinMap.set(pin.messageRefer.messageClientId, pin)
      this.msgMap.get(pin.messageRefer.messageClientId)?.setPinMessage(pin)
    })
  }

  /**
   * 缓存语音转文字结果
   * @param clientId 消息客户端 ID
   * @param voiceToText 转文字结果
   */
  cacheVoiceToText(clientId: string, voiceToText: string) {
    this.voiceToTextCache.set(clientId, voiceToText)
  }

  /**
   * 从缓存恢复语音转文字结果
   * @param msgInfo 消息信息
   */
  restoreVoiceToTextFromCache(msgInfo: NIMMessageInfo) {
    const cachedText = this.voiceToTextCache.get(msgInfo.message.messageClientId)
    if (cachedText) {
      msgInfo.voiceToText = cachedText
    }
  }

  removePinMessage(pinMsg: V2NIMMessagePin[]) {
    pinMsg.forEach(pin => {
      this.msgPinMap.delete(pin.messageRefer.messageClientId)
      this.msgMap.get(pin.messageRefer.messageClientId)?.setPinMessage(undefined)
    })
  }

  updateMessageReadReceipt(message: NIMMessageInfo) {

  }

  moveMessage(message: V2NIMMessage){
    // 如果是消息 message crateTime 》 lastMessage crateTime 需要调整消息位置
    const copiedArray = [...this.msgList.messageData];
    const oldIndex = this.msgList.searchPosition(message.messageClientId)
    const updatedElement = copiedArray[oldIndex];
    // 按新的createTime降序排序
    const sortedArray = [...copiedArray].sort((a, b) => a.message.createTime - b.message.createTime);
    const newIndex = sortedArray.findIndex(element => element === updatedElement)
    // 位置发生变换，进行reload
    if (oldIndex != newIndex) {
      this.msgList.reloadData()
    }
  }

  insertMessage(message: V2NIMMessage): NIMMessageInfo {
    const duplicateHandled = this.handleTeamCreateInviteDuplicate(message)
    if (duplicateHandled !== undefined) {
      return duplicateHandled
    }

    let addIndex = this.msgList.searchInsertPosition(message.createTime)
    if (addIndex > this.msgList.totalCount()) {
      let result: NIMMessageInfo = this.pushMessage(message)
      this.setReceiveMsg(true, [message])
      return result
    } else {
      let lastMessageTime = 0
      if (addIndex > 0) {
        lastMessageTime = this.msgList.getMessageList()[addIndex - 1]?.message.createTime;
      }
      let msgInfo = new NIMMessageInfo(message)
      msgInfo.setLastMessageTime(lastMessageTime)
      this.updateMessageReadReceipt(msgInfo)
      // 从缓存恢复语音转文字结果
      this.restoreVoiceToTextFromCache(msgInfo)
      this.msgMap.set(message.messageClientId, msgInfo)
      if (this.msgPinMap.has(message.messageClientId)) {
        msgInfo.setPinMessage(this.msgPinMap.get(message.messageClientId))
      }
      this.msgList.addData(addIndex, msgInfo)

      // 非尾部插入。
      // 该情况下可能展示时间，但是可能与新的一条消息时间间隔太小，会重复展示相同时间。因此该条展示后，需要检查与下条的展示时间是否相同。若相同，则隐藏下条消息时间。
      const changeIndex = addIndex + 1
      if (changeIndex < this.msgList.totalCount()) {
        const nextMsg: NIMMessageInfo = this.msgList.getData(changeIndex)
        nextMsg.setLastMessageTime(message.createTime)
        this.msgList.replaceData(changeIndex, nextMsg)
      }

      return msgInfo;
    }
  }

  pushMessage(message: V2NIMMessage): NIMMessageInfo {
    let current = this.getMessage(message.messageClientId)
    if (current !== undefined) {
      return current;
    }

    const duplicateHandled = this.handleTeamCreateInviteDuplicate(message)
    if (duplicateHandled !== undefined) {
      return duplicateHandled
    }

    let lastMessageTime = 0
    if (this.msgList.totalCount() > 0) {
      lastMessageTime = this.msgList.getMessageList()[this.msgList.totalCount() - 1]?.message.createTime;
    }
    let msgInfo = new NIMMessageInfo(message)
    msgInfo.setLastMessageTime(lastMessageTime)
    this.updateMessageReadReceipt(msgInfo)
    // 从缓存恢复语音转文字结果
    this.restoreVoiceToTextFromCache(msgInfo)
    this.msgList.push(msgInfo);
    this.msgMap.set(message.messageClientId, msgInfo)
    if (this.msgPinMap.has(message.messageClientId)) {
      msgInfo.setPinMessage(this.msgPinMap.get(message.messageClientId))
    }
    return msgInfo;
  }

  pushModifyMessage(message: V2NIMMessage): NIMMessageInfo | undefined {
    const current: NIMMessageInfo | undefined = this.getMessage(message.messageClientId)
    if (current !== undefined) {
      const idx: number = this.msgList.searchPosition(message.messageClientId) // TODO 目前以遍历方式更新，modify 频繁情况下（如流式消息）存在性能优化项。临时方案
      if (idx >= 0) {
        current.message = message
        this.msgList.getData(idx).message = message
        this.msgList.getData(idx).messageHeight = -1 // 重置高度，重新计算高度
        this.msgList.notifyDataChange(idx)
      }
      return current;
    } else {
      return undefined
    }
  }

  pushMessageInfo(msgInfo: NIMMessageInfo) {
    let current = this.getMessage(msgInfo.message.messageClientId)
    if (current !== undefined) {
      return;
    }
    let lastMessageTime = this.msgList.getMessageList()[this.msgList.totalCount() - 1]?.message.createTime;
    msgInfo.setLastMessageTime(lastMessageTime)
    this.updateMessageReadReceipt(msgInfo)
    this.restoreVoiceToTextFromCache(msgInfo)
    this.msgMap.set(msgInfo.message.messageClientId, msgInfo)
    if (this.msgPinMap.has(msgInfo.message.messageClientId)) {
      msgInfo.setPinMessage(this.msgPinMap.get(msgInfo.message.messageClientId))
    }
    this.msgList.push(msgInfo);
  }

  unshiftMessage(messageList: V2NIMMessage[]): NIMMessageInfo[] {
    let result: NIMMessageInfo[] = [];
    for (let index = 0; index < messageList.length; index++) {
      const duplicateHandled = this.handleTeamCreateInviteDuplicate(messageList[index])
      if (duplicateHandled !== undefined) {
        result.push(duplicateHandled)
        continue
      }

      let msg = new NIMMessageInfo(messageList[index]);
      if (index < messageList.length - 1) {
        msg.setLastMessageTime(messageList[index+1].createTime);
      }
      this.restoreVoiceToTextFromCache(msg)
      this.msgMap.set(msg.message.messageClientId, msg)
      if (this.msgPinMap.has(msg.message.messageClientId)) {
        msg.setPinMessage(this.msgPinMap.get(msg.message.messageClientId))
      }
      this.msgList.unshift(msg)
      result.push(msg);
    }

    return result;
  }

  deleteMessage(msgClientId: string, fallbackMessage?: V2NIMMessage) {
    const deletedMessage: NIMMessageInfo | undefined = this.getMessage(msgClientId)
    if (deletedMessage !== undefined) {
      this.setReceiveMsg(true, [deletedMessage.message], IsReceiveMsgOperation.DELETE)
    } else if (fallbackMessage !== undefined) {
      // Keep new-message count in sync when the revoked message is outside the loaded window.
      this.setReceiveMsg(true, [fallbackMessage], IsReceiveMsgOperation.DELETE)
    }
    this.msgList.delete(msgClientId)
    this.msgMap.delete(msgClientId)
    // 清理语音转文字缓存
    this.voiceToTextCache.delete(msgClientId)
  }

  revokeMessage(msgClientId: string, fallbackMessage?: V2NIMMessage) {
    this.deleteMessage(msgClientId, fallbackMessage)
  }

  getMessage(msgClientId: string): NIMMessageInfo | undefined {
    return this.msgMap.get(msgClientId)
  }

  searchPosition(msgClientId: string): number {
    return this.msgList.searchPosition(msgClientId)
  }

  notifyMessageChange(msgClientId: string): void {
    const index = this.msgList.searchPosition(msgClientId)
    if (index >= 0) {
      this.msgList.notifyDataChange(index)
    }
  }

  public cleanMessage() {
    this.msgList.clean()
    this.msgMap.clear()
  }

  private handleTeamCreateInviteDuplicate(message: V2NIMMessage): NIMMessageInfo | undefined {
    const duplicateMessage = this.findTeamCreateInviteDuplicate(message)
    if (!duplicateMessage) {
      return undefined
    }

    if (isLocalTeamCreateInviteMessage(message)) {
      return duplicateMessage
    }

    return this.replaceMessageInfo(duplicateMessage, message)
  }

  private findTeamCreateInviteDuplicate(message: V2NIMMessage): NIMMessageInfo | undefined {
    return this.msgList.getMessageList().find((item) => {
      return shouldCollapseTeamCreateInviteNotifications(item.message, message)
    })
  }

  private replaceMessageInfo(oldMessage: NIMMessageInfo, message: V2NIMMessage): NIMMessageInfo {
    const oldClientId = oldMessage.message.messageClientId
    const index = this.msgList.searchPosition(oldClientId)
    if (index < 0) {
      return oldMessage
    }

    const messageInfo = new NIMMessageInfo(message)
    messageInfo.setLastMessageTime(oldMessage.lastMessageTime)
    this.updateMessageReadReceipt(messageInfo)
    this.restoreVoiceToTextFromCache(messageInfo)
    if (this.msgPinMap.has(message.messageClientId)) {
      messageInfo.setPinMessage(this.msgPinMap.get(message.messageClientId))
    }

    this.msgMap.delete(oldClientId)
    this.voiceToTextCache.delete(oldClientId)
    this.msgMap.set(message.messageClientId, messageInfo)
    this.msgList.replaceData(index, messageInfo)
    return messageInfo
  }
}


// Basic implementation of IDataSource to handle data listener
export class MessageDataSource implements IDataSource {
  messageData: NIMMessageInfo[] = [];
  private listeners: DataChangeListener[] = [];

  public totalCount(): number {
    return this.messageData.length;
  }

  public getData(index: number): NIMMessageInfo {
    return this.messageData[index];
  }

  public addData(index: number, data: NIMMessageInfo): void {
    this.messageData.splice(index, 0, data);
    this.notifyDataAdd(index);
  }

  public replaceData(index: number, data: NIMMessageInfo): void {
    this.messageData.splice(index, 1, data);
    this.notifyDataChange(index);
  }

  public push(data: NIMMessageInfo): void {
    this.messageData.push(data);
    this.notifyDataAdd(this.messageData.length - 1);
  }

  public unshift(data: NIMMessageInfo): void {
    this.messageData.unshift(data);
    this.notifyDataAdd(0);
  }

  public unshiftList(data: NIMMessageInfo[]): void {
    data.forEach(element => {
      this.messageData.unshift(element);
    })

    this.notifyDatasetChange([{
      type: DataOperationType.ADD,
      index: 0,
      count: data.length
    }]);
  }

  public pushList(data: NIMMessageInfo[]): void {
    data.forEach(element => {
      this.messageData.push(element);
    });
    this.notifyDataAdd(this.messageData.length - 1);
  }

  public delete(msgClientId: string) {
    // 用下标循环：forEach 里的 return 只跳出当前回调，splice 后还会继续遍历已变数组
    for (let index = this.messageData.length - 1; index >= 0; index--) {
      if (msgClientId === this.messageData[index].message.messageClientId) {
        this.messageData.splice(index, 1)
        this.notifyDataDelete(index)
        break
      }
    }
  }

  public deleteWithIndex(index: number) {
    if (index >= 0 && index < this.messageData.length) {
      this.messageData.splice(index, 1)
      this.notifyDataDelete(index)
    }
  }

  public reloadData(): void {
    // 1. 元素重新排序
    this.messageData.sort((a, b) => a.message.createTime - b.message.createTime)
    // 2. 通知视图更新
    this.notifyDataReload()
  }

  public searchInsertPosition(creatTime: number): number {
    for (let index = this.messageData.length - 1; index >= 0; index--) {
      if (creatTime > this.messageData[index].getCreateTime()) {
        return index + 1;
      }
    }
    return 0;
  }

  public searchPosition(clientId: string): number {
    for (let index = this.messageData.length - 1; index >= 0; index--) {
      if (clientId == this.messageData[index].getMessageClientId()) {
        return index;
      }
    }
    return -1;
  }

  public clean() {
    while (this.messageData.length > 0) {
      this.messageData.pop()
    }
  }

  public getMessageList(): NIMMessageInfo[] {
    return this.messageData;
  }

  // 该方法为框架侧调用，为LazyForEach组件向其数据源处添加listener监听
  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  // 该方法为框架侧调用，为对应的LazyForEach组件在数据源处去除listener监听
  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }

  // 通知LazyForEach组件需要重载所有子组件
  notifyDataReload(): void {
    this.listeners.forEach(listener => {
      listener.onDataReloaded();
    })
  }

  // 通知LazyForEach组件需要在index对应索引处添加子组件
  notifyDataAdd(index: number): void {
    this.listeners.forEach(listener => {
      listener.onDataAdd(index);
    })
  }

  // 通知LazyForEach组件在index对应索引处数据有变化，需要重建该子组件
  notifyDataChange(index: number): void {
    this.listeners.forEach(listener => {
      listener.onDataChange(index);
    })
  }

  // 通知LazyForEach组件需要在index对应索引处删除该子组件
  notifyDataDelete(index: number): void {
    this.listeners.forEach(listener => {
      listener.onDataDelete(index);
    })
  }

  // 通知LazyForEach组件将from索引和to索引处的子组件进行交换
  notifyDataMove(from: number, to: number): void {
    this.listeners.forEach(listener => {
      listener.onDataMove(from, to);
    })
  }

  // 通知LazyForEach组件将from索引和to索引处的子组件进行交换
  notifyDatasetChange(operation: DataAddOperation[]): void {
    this.listeners.forEach(listener => {
      listener.onDatasetChange(operation);
    })
  }
  // 通知LazyForEach组件将from索引和to索引处的子组件进行交换
  notifyDatasetReload(operation: DataReloadOperation[]): void {
    this.listeners.forEach(listener => {
      listener.onDatasetChange(operation);
    })
  }
}
