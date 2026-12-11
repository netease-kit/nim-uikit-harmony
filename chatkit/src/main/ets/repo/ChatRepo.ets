import { FeatureFlags } from '@nimkit/common';
/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import {
  NIMEStrAnyObj,
  V2NIMAddCollectionParams,
  V2NIMCollection,
  V2NIMCollectionOption,
  V2NIMCustomNotification,
  V2NIMMessage,
  V2NIMMessageAIRegenParams,
  V2NIMMessageAIStreamStopParams,
  V2NIMMessageDeletedNotification,
  V2NIMMessageListOption,
  V2NIMMessageListResult,
  V2NIMMessagePin,
  V2NIMMessagePinNotification,
  V2NIMMessageQuickComment,
  V2NIMMessageQuickCommentNotification,
  V2NIMMessageRefer,
  V2NIMMessageListener,
  V2NIMMessageRevokeNotification,
  V2NIMMessageRevokeParams,
  V2NIMMessageSearchExParams,
  V2NIMMessageSearchParams,
  V2NIMMessageSearchResult,
  V2NIMP2PMessageReadReceipt,
  V2NIMSendCustomNotificationParams,
  V2NIMSendMessageParams,
  V2NIMSendMessageResult,
  V2NIMTextTranslateParams,
  V2NIMTextTranslationResult,
  V2NIMTeamMessageReadReceipt,
  V2NIMTeamMessageReadReceiptDetail,
  V2NIMThreadMessageListResult,
  V2NIMVoiceToTextParams
} from '@nimsdk/base';
import { ChatKitClient } from '../ChatKitClient';
import { MessageCallback, MessageSendParams } from '../listener/MessageCallback';

export class ChatRepo {
  /**
   * 消息发送回调（用于在发送前拦截和修改消息）
   * 通过 IMKitCustomFactory.setMessageSendCallback() 设置
   */
  static sendCallback: MessageCallback | undefined = undefined;
  /**
   * 发送消息
   * @param sendFn 消息接受处理方法
   */
  static onSendMessage(sendFn: (message: V2NIMMessage) => void) {
    ChatKitClient.nim.messageService?.on('onSendMessage', sendFn);
  }

  /**
   * 发送消息
   * @param revokeFn 撤回消息处理方法
   */
  static offSendMessage(receiveFn: (message: V2NIMMessage) => void) {
    ChatKitClient.nim.messageService?.off('onSendMessage', receiveFn);
  }

  /**
   * 接受消息
   * @param revokeFn 撤回消息处理方法
   */
  static onReceiverMessage(receiveFn: (messageList: V2NIMMessage[]) => void) {
    ChatKitClient.nim.messageService?.on('onReceiveMessages', receiveFn);
  }

  /**
   * 接受消息
   * @param revokeFn 撤回消息处理方法
   */
  static offReceiverMessage(receiveFn: (messageList: V2NIMMessage[]) => void) {
    ChatKitClient.nim.messageService?.off('onReceiveMessages', receiveFn);
  }

  /**
   * 删除消息
   * @param revokeFn 撤回消息处理方法
   */
  static onDeleteMessage(deleteFn: (messageList: V2NIMMessageDeletedNotification[]) => void) {
    ChatKitClient.nim.messageService?.on('onMessageDeletedNotifications', deleteFn);
  }

  /**
   * 删除消息
   * @param revokeFn 撤回消息处理方法
   */
  static offDeleteMessage(deleteFn: (messageList: V2NIMMessageDeletedNotification[]) => void) {
    ChatKitClient.nim.messageService?.off('onMessageDeletedNotifications', deleteFn);
  }

  /**
   * 注册撤回消息监听
   * @param revokeFn 撤回消息处理方法
   */
  static onRevokeMessage(revokeFn: (messageList: V2NIMMessageRevokeNotification[]) => void) {
    ChatKitClient.nim.messageService?.on('onMessageRevokeNotifications', revokeFn);
  }

  /**
   * 取消注册撤回消息监听
   * @param revokeFn 撤回消息处理方法
   */
  static offRevokeMessage(revokeFn: (messageList: V2NIMMessageRevokeNotification[]) => void) {
    ChatKitClient.nim.messageService?.off('onMessageRevokeNotifications', revokeFn);
  }

  /**
   * 移除消息事件的全部监听
   *
   * 注意：会清空该事件下所有 listener（不区分注册方），调用方需确保不会误伤其他模块。
   *
   * @param eventName 消息事件名（可空，省略时清空消息模块全部事件监听），如 'onMessageRevokeNotifications'
   */
  static removeAllListeners(eventName?: keyof V2NIMMessageListener) {
    ChatKitClient.nim.messageService?.removeAllListeners(eventName);
  }

  /**
   * 注册单聊消息已读回执监听
   * @param receiptsFn 单聊消息已读回执处理方法
   */
  static onP2PMessageReadReceipts(receiptsFn: (messageList: V2NIMP2PMessageReadReceipt[]) => void) {
    ChatKitClient.nim.messageService?.on('onReceiveP2PMessageReadReceipts', receiptsFn);
  }

  /**
   * 取消注册单聊消息已读回执监听
   * @param receiptsFn 单聊消息已读回执处理方法
   */
  static offP2PMessageReadReceipts(receiptsFn: (messageList: V2NIMP2PMessageReadReceipt[]) => void) {
    ChatKitClient.nim.messageService?.off('onReceiveP2PMessageReadReceipts', receiptsFn);
  }

  /**
   * 注册群消息已读回执监听
   * @param receiptsFn 群消息已读回执处理方法
   */
  static onReceiveTeamMessageReadReceipts(receiptsFn: (messageList: V2NIMTeamMessageReadReceipt[]) => void) {
    ChatKitClient.nim.messageService?.on('onReceiveTeamMessageReadReceipts', receiptsFn);
  }

  /**
   * 取消注册群消息已读回执监听
   * @param receiptsFn 群消息已读回执处理方法
   */
  static offReceiveTeamMessageReadReceipts(receiptsFn: (messageList: V2NIMTeamMessageReadReceipt[]) => void) {
    ChatKitClient.nim.messageService?.off('onReceiveTeamMessageReadReceipts', receiptsFn);
  }

  /**
   * 注册PIN消息监听
   * @param pinFn PIN消息监听处理方法
   */
  static onMessagePinNotification(pinFn: (notification: V2NIMMessagePinNotification) => void) {
    ChatKitClient.nim.messageService?.on('onMessagePinNotification', pinFn);
  }

  /**
   * 取消注册PIN消息监听
   * @param pinFn PIN消息监听处理方法
   */
  static offMessagePinNotification(pinFn: (notification: V2NIMMessagePinNotification) => void) {
    ChatKitClient.nim.messageService?.off('onMessagePinNotification', pinFn);
  }

  /**
   * 注册更新消息监听
   * @param modifyFn PIN消息监听处理方法
   */
  static onReceiveMessagesModified(modifyFn: (messageList: V2NIMMessage[]) => void) {
    ChatKitClient.nim.messageService?.on('onReceiveMessagesModified', modifyFn);
  }

  /**
   * 取消更新消息监听
   * @param modifyFn PIN消息监听处理方法
   */
  static offReceiveMessagesModified(modifyFn: (messageList: V2NIMMessage[]) => void) {
    ChatKitClient.nim.messageService?.off('onReceiveMessagesModified', modifyFn);
  }

  /**
   * 查询消息
   * @param option
   * @returns
   */
  static async getMessageList(option: V2NIMMessageListOption): Promise<V2NIMMessage[]> {
    let messageList = await ChatKitClient.nim.messageService!!.getMessageList(option)
    return messageList;
  }

  /**
   * 根据 messageRefers 批量查询消息
   * @param option
   * @returns
   */
  static async getMessageListByRefers(messageRefers: V2NIMMessageRefer[]): Promise<V2NIMMessage[]> {
    let messageList = await ChatKitClient.nim.messageService!!.getMessageListByRefers(messageRefers)
    return messageList ?? [];
  }

  /**
   * 从本地查询 Thread 消息列表
   * @param message 根消息引用
   * @returns Thread 根消息及本地回复列表
   */
  static async getLocalThreadMessageList(message: V2NIMMessageRefer): Promise<V2NIMThreadMessageListResult> {
    return await ChatKitClient.nim.messageService!!.getLocalThreadMessageList(message)
  }

  /**
   * 检索云端的消息
   *
   * @param params 检索参数
   */
  static async searchCloudMessages(params: V2NIMMessageSearchParams): Promise<V2NIMMessage[]> {
    if (!FeatureFlags.search) {
      return []
    }
    let messageList = await ChatKitClient.nim.messageService!!.searchCloudMessages(params)
    return messageList ?? [];
  }

  /**
   * 检索本地 FTS 消息
   *
   * @param params 检索参数
   */
  static async searchLocalMessages(params: V2NIMMessageSearchExParams): Promise<V2NIMMessageSearchResult> {
    const searchResult: V2NIMMessageSearchResult = await ChatKitClient.nim.messageService!.searchLocalMessages(params)
    return searchResult;
  }

  /**
   * 检索云端 FTS 消息
   *
   * @param params 检索参数
   */
  static async searchCloudMessagesEx(params: V2NIMMessageSearchExParams): Promise<V2NIMMessageSearchResult> {
    const searchResult: V2NIMMessageSearchResult = await ChatKitClient.nim.messageService!.searchCloudMessagesEx(params)
    return searchResult;
  }

  /**
   * 获取消息列表（扩展版）
   * 支持分页和更多查询选项
   *
   * @param option 查询参数
   * @returns 消息列表结果，包含消息数组和是否有更多
   */
  static async getMessageListEx(option: V2NIMMessageListOption): Promise<V2NIMMessageListResult> {
    const result: V2NIMMessageListResult = await ChatKitClient.nim.messageService!.getMessageListEx(option)
    return result;
  }

  /**
   * 发送消息
   *
   * @param message 消息体, 由 V2NIMMessageCreator 的对应方法创建
   * @param conversationId 会话 id
   * @param params 发送消息相关配置参数
   * @param progress 发送消息进度回调. 作用于需要上传的文件，图片，音视频消息
   */
  static async sendMessage(
    message: V2NIMMessage,
    conversationId: string,
    params?: V2NIMSendMessageParams,
    progress?: (percentage: number) => void
  ): Promise<V2NIMSendMessageResult | undefined> {
    const prepared = ChatRepo.prepareMessageForSend(message, conversationId, params)
    if (prepared === undefined) {
      // 返回 undefined 则拦截该消息不发送
      return undefined
    }
    return ChatRepo.sendPreparedMessage(prepared, progress)
  }

  /**
   * 同步执行 beforeSend 回调，允许 demo 层修改消息和参数。
   * 返回 undefined 表示被拦截；调用方可以据此在进入网络发送前就决定后续动作（如清空输入框）。
   */
  static prepareMessageForSend(message: V2NIMMessage, conversationId: string,
    params?: V2NIMSendMessageParams): MessageSendParams | undefined {
    if (!ChatRepo.sendCallback) {
      const originParams: MessageSendParams = {
        conversationId: conversationId,
        message: message,
        params: params
      }
      return originParams
    }

    const sendParams: MessageSendParams = {
      conversationId: conversationId,
      message: message,
      params: params
    }
    const customParams = ChatRepo.sendCallback.beforeSend(sendParams)
    if (customParams === undefined) {
      return undefined
    }
    const preparedParams: MessageSendParams = {
      conversationId: conversationId,
      message: customParams.message,
      params: customParams.params
    }
    return preparedParams
  }

  /** 发送已通过 beforeSend 的消息，不会再触发宿主回调 */
  static async sendPreparedMessage(prepared: MessageSendParams,
    progress?: (percentage: number) => void): Promise<V2NIMSendMessageResult | undefined> {
    return ChatKitClient.nim.messageService?.sendMessage(prepared.message, prepared.conversationId, prepared.params,
      progress);
  }

  /** 回复已通过 beforeSend 的消息，不会再触发宿主回调 */
  static async sendPreparedReplyMessage(prepared: MessageSendParams, replyMessage: V2NIMMessage,
    progress?: (percentage: number) => void): Promise<V2NIMSendMessageResult | undefined> {
    return ChatKitClient.nim.messageService?.replyMessage(prepared.message, replyMessage, prepared.params, progress);
  }

  /**
   * 回复消息
   *
   * @param message 需要发送的消息体, 由 V2NIMMessageCreator 的对应方法创建
   * @param replyMessage 被回复的消息
   * @param params 发送消息相关配置参数
   * @param progress 发送消息进度回调. 作用于需要上传的文件，图片，音视频消息
   */
  static async replyMessage(message: V2NIMMessage, replyMessage: V2NIMMessage,
    params?: V2NIMSendMessageParams,
    progress?: (percentage: number) => void): Promise<V2NIMSendMessageResult | undefined> {
    const prepared = ChatRepo.prepareMessageForSend(message, replyMessage.conversationId, params)
    if (prepared === undefined) {
      // 返回 undefined 则拦截该消息不发送
      return undefined
    }
    return ChatRepo.sendPreparedReplyMessage(prepared, replyMessage, progress)
  }

  /**
   * 停止 AI 流式消息输出
   *
   * @param message 需要停止的 AI 消息
   * @param params 停止参数
   */
  static async stopAIStreamMessage(message: V2NIMMessage, params: V2NIMMessageAIStreamStopParams): Promise<void> {
    return ChatKitClient.nim.messageService?.stopAIStreamMessage(message, params);
  }

  /**
   * 重新生成 AI 消息回答
   *
   * @param message 需要重新生成的 AI 消息
   * @param params 重新生成参数
   */
  static async regenAIMessage(message: V2NIMMessage, params: V2NIMMessageAIRegenParams): Promise<void> {
    return ChatKitClient.nim.messageService?.regenAIMessage(message, params);
  }

  /**
   * 插入一条本地消息， 该消息不会发送。该消息不会多端同步，只是本端显示
   * @param message 需要插入的消息体
   * @param conversationId 会话 ID
   * @param senderId 消息发送者账号
   * @param createTime 指定插入消息时间
   * @returns 插入成功的 message
   */
  static async insertMessageToLocal(message: V2NIMMessage, conversationId: string, senderId?: string,
    createTime?: number): Promise<V2NIMMessage> {
    const res = ChatKitClient.nim.messageService?.insertMessageToLocal(message, conversationId, senderId, createTime);
    return res!;
  }

  /**
   * 撤回消息
   *
   * @param message 需要撤回的消息
   * @param params 撤回消息相关参数
   */
  static async revokeMessage(message: V2NIMMessage, params?: V2NIMMessageRevokeParams): Promise<void> {
    const res = await ChatKitClient.nim.messageService?.revokeMessage(message, params);
    return res!;
  }

  /**
   * 删除单条消息
   *
   * 注: 操作成功后, SDK 会抛出事件 {@link V2NIMMessageListener.onMessageDeletedNotifications | V2NIMMessageListener.onMessageDeletedNotifications}
   *
   * @param message 需要删除的消息
   * @param serverExtension 扩展字段
   */
  static async deleteMessage(message: V2NIMMessage, serverExtension?: string,
    onlyDeleteLocal?: boolean): Promise<void> {
    const res = await ChatKitClient.nim.messageService?.deleteMessage(message, serverExtension, onlyDeleteLocal);
    return res!;
  }

  /**
   * 批量删除消息
   *
   * 注: 操作成功后, SDK 会抛出事件 {@link V2NIMMessageListener.onMessageDeletedNotifications | V2NIMMessageListener.onMessageDeletedNotifications} <br/>
   * - 所删除的消息必须是同一会话的消息 <br/>
   * - 限制一次最多删除 50 条消息
   *
   * @param messages 需要删除的消息
   * @param serverExtension 扩展字段
   */
  static async deleteMessages(messages: V2NIMMessage[], serverExtension?: string,
    onlyDeleteLocal?: boolean): Promise<void> {
    const res = await ChatKitClient.nim.messageService?.deleteMessages(messages, serverExtension, onlyDeleteLocal);
    return res!;
  }

  /**
   * pin 一条消息
   *
   * @param message 需要被 pin 的消息体
   * @param serverExtension 扩展字段
   *
   * 注: 操作成功后, SDK 会抛出事件 {@link V2NIMMessageListener.onMessagePinNotification | V2NIMMessageListener.onMessagePinNotification}
   */
  static async pinMessage(message: V2NIMMessage, serverExtension?: string): Promise<void> {
    const res = await ChatKitClient.nim.messageService?.pinMessage(message, serverExtension);
    return res!;
  }

  /**
   * 取消一条Pin消息
   *
   * @param messageRefer 需要被取消 pin 的消息摘要
   * @param serverExtension 扩展字段
   */
  static async unpinMessage(messageRefer: V2NIMMessageRefer, serverExtension?: string): Promise<void> {
    const res = await ChatKitClient.nim.messageService?.unpinMessage(messageRefer, serverExtension);
    return res!;
  }

  /**
   * 获取 pin 消息列表
   *
   * @param conversationId 会话 ID
   */
  static async getPinnedMessageList(conversationId: string): Promise<V2NIMMessagePin[]> {
    const res = ChatKitClient.nim.messageService?.getPinnedMessageList(conversationId);
    return res!;
  }

  /**
   * 添加一个快捷回复
   * @param message
   * @param index
   * @returns
   */
  static async addQuickComment(message: V2NIMMessage, index: number): Promise<void> {
    return await ChatKitClient.nim.messageService?.addQuickComment(message, index)
  }

  /**
   * 删除一个快捷回复
   * @param messageRefer
   * @param index
   * @returns
   */
  static async removeQuickComment(messageRefer: V2NIMMessageRefer, index: number): Promise<void> {
    return await ChatKitClient.nim.messageService?.removeQuickComment(messageRefer, index)
  }

  /**
   * 获取快捷回复列表
   * @param messages
   * @returns
   */
  static async getQuickCommentList(messages: V2NIMMessage[]): Promise<NIMEStrAnyObj | undefined> {
    return await ChatKitClient.nim.messageService?.getQuickCommentList(messages)
  }

  /**
   * 监听快捷回复
   * @param listener
   */
  static onMessageQuickCommentNotification(listener: (notification: V2NIMMessageQuickCommentNotification) => void): void {
    ChatKitClient.nim.messageService?.on('onMessageQuickCommentNotification', listener)
  }

  /**
   * 取消监听快捷回复
   * @param listener
   */
  static offMessageQuickCommentNotification(listener: (notification: V2NIMMessageQuickCommentNotification) => void): void {
    ChatKitClient.nim.messageService?.off('onMessageQuickCommentNotification', listener)
  }

  /**
   * 添加一个收藏
   *
   * @param params 添加收藏的相关参数
   */
  static async addCollection(params: V2NIMAddCollectionParams): Promise<V2NIMCollection> {
    const res = await ChatKitClient.nim.messageService?.addCollection(params)
    return res!;
  }

  /**
   * 移除相关收藏
   *
   * @param collections 需要移除的相关收藏
   */
  static async removeCollections(collections: V2NIMCollection[]): Promise<number> {
    const res = await ChatKitClient.nim.messageService?.removeCollections(collections)
    return res!;
  }

  /**
   * 按条件分页获取收藏信息
   *
   * @param option 查询参数
   */
  static async getCollectionListByOption(option: V2NIMCollectionOption): Promise<V2NIMCollection[]> {
    const res = ChatKitClient.nim.messageService?.getCollectionListByOption(option)
    return res!;
  }

  /**
   * 构造文本消息
   *
   * @param text 文本内容. 不允许为空字符串
   *
   * @example
   * ```
   * const message = nim.V2NIMMessageCreator.createTextMessage('hello world')
   * ```
   */
  static createTextMessage(text: string): V2NIMMessage {
    return ChatKitClient.nim.messageCreator.createTextMessage(text);
  }

  /**
   * 构造图片消息
   *
   * @param imagePath 图片文件路径
   * @param name 文件显示名称
   * @param sceneName 场景名
   * @param width 图片宽度.
   * @param height 图片高度.
   */
  static async createImageMessage(imagePath: string, name?: string, sceneName?: string, width?: number,
    height?: number): Promise<V2NIMMessage> {
    const imageMessage: V2NIMMessage = await ChatKitClient.nim.messageCreator.createImageMessage(imagePath, name, sceneName, width, height);
    imageMessage.text = name
    return imageMessage;
  }

  /**
   * 构造语音消息
   *
   * @param audioPath 语音文件地址
   * @param name 文件显示名称
   * @param sceneName 场景名
   * @param duration 音频时长
   */
  static async createAudioMessage(audioPath: string, name?: string, sceneName?: string,
    duration?: number): Promise<V2NIMMessage> {
    return ChatKitClient.nim.messageCreator.createAudioMessage(audioPath, name, sceneName, duration);
  }

  /**
   * 构造视频消息
   *
   * @param videoPath 视频文件地址
   * @param name 文件显示名称
   * @param sceneName 场景名
   * @param duration 视频时长
   * @param width 视频宽度
   * @param height 视频高度
   */
  static async createVideoMessage(videoPath: string, name?: string, sceneName?: string, duration?: number,
    width?: number, height?: number): Promise<V2NIMMessage> {
    const videoMessage: V2NIMMessage = await ChatKitClient.nim.messageCreator.createVideoMessage(videoPath, name, sceneName, duration, width, height);
    videoMessage.text = name
    return videoMessage;
  }

  /**
   * 构造文件消息
   *
   * @param filePath 文件地址
   * @param name 文件显示名称
   * @param sceneName 场景名
   */
  static async createFileMessage(filePath: string, name?: string, sceneName?: string): Promise<V2NIMMessage> {
    const fileMessage: V2NIMMessage = await ChatKitClient.nim.messageCreator.createFileMessage(filePath, name, sceneName);
    fileMessage.text = name
    return fileMessage;
  }

  /**
   * 构造地理位置消息
   *
   * @param latitude 纬度
   * @param longitude 经度
   * @param address 详细位置信息
   */
  static createLocationMessage(latitude: number, longitude: number, address: string): V2NIMMessage {
    return ChatKitClient.nim.messageCreator.createLocationMessage(latitude, longitude, address);
  }

  /**
   * 构造自定义消息消息
   *
   * @param text 文本
   * @param rawAttachment 自定义的附件内容
   */
  static createCustomMessage(text: string, rawAttachment: string): V2NIMMessage {
    return ChatKitClient.nim.messageCreator.createCustomMessage(text, rawAttachment);
  }

  /**
   * 构造转发消息，消息内容与原消息一样
   *
   * 其它端怕抛 error 导致应用崩溃，所以这里不抛 error，而是返回 null
   *
   * @param message 需要转发的消息体
   */
  static createForwardMessage(message: V2NIMMessage): V2NIMMessage | null {
    return ChatKitClient.nim.messageCreator.createForwardMessage(message);
  }

  /**
   * 构造提示消息
   *
   * @param text 提示文本
   */
  static createTipsMessage(text: string): V2NIMMessage {
    return ChatKitClient.nim.messageCreator.createTipsMessage(text);
  }

  /**
   * 插入一条本地消息， 该消息不会发送。该消息不会多端同步，只是本端显示
   * @param message 需要插入的消息体
   * @param conversationId 会话 ID
   */
  static async saveLocalMessage(msg: V2NIMMessage, conversationId: string, senderId: string,
    createTime: number): Promise<void> {
    const messageService = ChatKitClient.nim.messageService
    if (!messageService) {
      // 服务未就绪不能静默成功：调用方（撤回提示落库）会误以为已持久化
      throw new Error('messageService not ready')
    }
    // insertMessageToLocal 返回 Promise<V2NIMMessage>，这里只关心成败，保持 Promise<void> 契约
    await messageService.insertMessageToLocal(msg, conversationId, senderId, createTime)
  }

  /**
   * 查询点对点消息已读回执
   * @param conversationId 会话 id
   */
  static async getP2PMessageReceipt(conversationId: string): Promise<V2NIMP2PMessageReadReceipt | undefined> {
    return await ChatKitClient.nim.messageService?.getP2PMessageReceipt(conversationId)
  }

  /**
   * 获取群消息已读回执状态详情
   *
   * @param msg 需要查询已读回执状态的消息
   * @param memberAccountIds 查找指定的账号列表已读未读
   *                              为空表示查询全部
   *                              同时作用于已读未读账号列表和人数
   */
  static getTeamMessageReceiptDetail(msg: V2NIMMessage,
    memberAccountIds?: string[]): Promise<V2NIMTeamMessageReadReceiptDetail> {
    return ChatKitClient.nim.messageService!!.getTeamMessageReceiptDetail(
      msg, memberAccountIds
    )
  }

  /**
   * 发送消息已读回执
   *
   * @param message 点对点会话收到的对方最后一条消息
   */
  static async sendP2PMessageReceipt(message: V2NIMMessage): Promise<void> {
    return ChatKitClient.nim.messageService?.sendP2PMessageReceipt(message)
  }

  /**
   * 获取群消息已读回执状态
   *
   * @param messages 获取群消息已读回执状态. 限制一批最多 50 个且所有消息必须属于同一个会话
   */
  static async getTeamMessageReceipts(messages: V2NIMMessage[]): Promise<V2NIMTeamMessageReadReceipt[] | undefined> {
    return ChatKitClient.nim.messageService?.getTeamMessageReceipts(messages)
  }

  /**
   * 发送群消息已读回执
   *
   * @param messages 需要发送已读回执的消息列表. 限制一批最多 50 个且所有消息必须属于同一个会话
   */
  static async sendTeamMessageReceipt(messages: V2NIMMessage[]): Promise<void> {
    return ChatKitClient.nim.messageService?.sendTeamMessageReceipts(messages)
  }

  /**
   * 更新消息本地扩展字段
   * @param message 需要更新的消息体
   * @param localExtension 本地扩展字段
   * @return 更新成功的消息体
   */
  static async updateMessageLocalExtension(message: V2NIMMessage, localExtension: string): Promise<V2NIMMessage | undefined> {
    return ChatKitClient.nim.messageService?.updateMessageLocalExtension(message, localExtension)
  }

  /**
   * 文本翻译
   * @param params 翻译参数
   * @returns 翻译结果
   */
  static async translateText(params: V2NIMTextTranslateParams): Promise<V2NIMTextTranslationResult | undefined> {
    return ChatKitClient.nim.messageService?.translateText(params)
  }

  /**
   * 发送自定义通知
   * @param conversationId 会话 ID
   * @param content 通知内容（JSON 字符串，如 {"typing": 1}）
   * @param params 发送参数配置
   */
  static async sendCustomNotification(
    conversationId: string,
    content: string,
    params?: V2NIMSendCustomNotificationParams
  ): Promise<void> {
    return ChatKitClient.nim.notificationService?.sendCustomNotification(conversationId, content, params)
  }

  /**
   * 注册自定义通知监听
   * @param receiveFn 自定义通知接收处理方法
   */
  static onReceiveCustomNotifications(receiveFn: (notifications: V2NIMCustomNotification[]) => void) {
    ChatKitClient.nim.notificationService?.on('onReceiveCustomNotifications', receiveFn)
  }

  /**
   * 取消注册自定义通知监听
   * @param receiveFn 自定义通知接收处理方法
   */
  static offReceiveCustomNotifications(receiveFn: (notifications: V2NIMCustomNotification[]) => void) {
    ChatKitClient.nim.notificationService?.off('onReceiveCustomNotifications', receiveFn)
  }

  /**
   * 语音转文字
   * @param params 语音转文字参数
   * @returns 转换后的文字
   */
  static async voiceToText(params: V2NIMVoiceToTextParams): Promise<string> {
    const result = await ChatKitClient.nim.messageService?.voiceToText(params)
    return result ?? ''
  }
}
