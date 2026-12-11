/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { Logger } from '@nimkit/common';
import { NIMMessageInfo } from '../model/NIMMessageInfo';
import { AIErrorCode } from '@nimkit/chatkit';
import Hash from '@ohos.file.hash';
import { image } from '@kit.ImageKit';
import fs from '@ohos.file.fs';
import {
  V2NIMMessage,
  V2NIMMessageAudioAttachment,
  V2NIMMessageCallAttachment,
  V2NIMMessageFileAttachment,
  V2NIMMessageImageAttachment,
  V2NIMMessageNotificationType,
  V2NIMMessageType,
  V2NIMMessageVideoAttachment
} from '@nimsdk/base/src/main/ets/nim/sdk/V2NIMMessageService';
import {
  IM_ELITE_SDK_VERSION_HUMAN,
  V2NIMConversationType,
  V2NIMErrorCode,
  V2NIMMessageNotificationAttachment,
  V2NIMMessageSendingState,
  V2NIMTeamAgreeMode,
  V2NIMTeamChatBannedMode,
  V2NIMTeamInviteMode,
  V2NIMTeamJoinMode,
  V2NIMTeamUpdateInfoMode
} from '@nimsdk/base';
import {
  accountAll,
  aitKey,
  ChatKitClient,
  ChatRepo,
  CustomMessageUtils,
  getAitModelFromJson,
  keyExtensionAtAll,
  keyExtensionSticky,
  keyExtensionTopSticky,
  getMultiLinePreviewFromAttachment,
  keyExtensionLastOptType,
  keyReplyMsgKey,
  MergedMessageAttachment,
  mergedMessageAvatarKey,
  mergedMessageCustomType,
  mergedMessageNickKey,
  multiForwardFileName,
  multiLineMessageCustomType,
  StorageRepo,
  typeExtensionAllowAll,
  typeExtensionStickyAdd
} from '@nimkit/chatkit';
import { DeviceUtils } from './DeviceUtils';
import { FileUtils } from './FileUtils';
import { ChatConst } from '../constants/ChatConst';
import { DateUtils } from './DateUtils';
import { NEEmojiManager, NEEmojiParseResult } from '../manager/NEEmojiManager';
import { ChatInfo } from '../model/ChatInfo';
import { JSON } from '@kit.ArkTS';
import { ImagesIndexModel, NECommonUtils, resolveImageRotation } from '@nimkit/common';
import { fileUri } from '@kit.CoreFileKit';
import { BusinessError, systemDateTime } from '@kit.BasicServicesKit';
import { isCharacterEmoji, isLastCharacterEmoji, openFileWithApp, sliceContent } from '../common/ChatUtils';
import { ChatAitNode } from '../model/ChatAitNode';
import { media } from '@kit.MediaKit';

// 获取群通知消息内容
export function getNotificationMessageContent(messageInfo: NIMMessageInfo, chatUserInfo: ChatInfo): string {

  // 邀请通知
  if (messageInfo.message.attachment != null && messageInfo.message.attachment as V2NIMMessageNotificationAttachment) {
    let attachment = messageInfo.message.attachment as V2NIMMessageNotificationAttachment
    let fromAccount = messageInfo.message.senderId;
    if (fromAccount === ChatKitClient.getLoginUserId()) {
      fromAccount = getContext().resourceManager.getStringByNameSync('chat_current_user_name')
    } else {
      fromAccount = chatUserInfo?.getChatUserShowName(messageInfo.message.senderId)
    }
    let targetName = '';
    attachment.targetIds?.forEach(element => {
      let name = ''
      if (element == ChatKitClient.getLoginUserId()) {
        name = getContext().resourceManager.getStringByNameSync('chat_current_user_name')
      } else {
        name = chatUserInfo?.getChatUserShowName(element)
      }
      if (targetName.length > 0) {
        targetName = targetName + ','
      }
      targetName = targetName + name
    });

    if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_INVITE ||
      attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_SUPER_TEAM_INVITE) {
      // 超大群邀请与普通群邀请文案一致，缺分支会导致通知内容恒为空、气泡整块不渲染
      let inviteContent = getContext().resourceManager.getStringByNameSync('chat_team_notify_invite_title')
      let inviteJoin = getContext().resourceManager.getStringByNameSync('chat_team_notify_invite_join')
      return fromAccount + inviteContent.toString() + targetName + inviteJoin;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_APPLY_PASS ||
      attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_SUPER_TEAM_APPLY_PASS) {
      let inviteJoin = getContext().resourceManager.getStringByNameSync('chat_team_notify_invite_join')
      return (targetName.length > 0 ? targetName : fromAccount) + inviteJoin;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_INVITE_ACCEPT ||
      attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_SUPER_TEAM_INVITE_ACCEPT) {
      let inviteJoin = getContext().resourceManager.getStringByNameSync('chat_team_notify_invite_join')
      return fromAccount + inviteJoin;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_KICK) {
      let kickContent = getContext().resourceManager.getStringByNameSync('chat_team_notify_kick_title');
      return targetName + kickContent;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_OWNER_TRANSFER) {
      // 群主转移通知：xxx转移了群主身份给你（或者xxx）
      let transferContent = getContext().resourceManager.getStringByNameSync('chat_team_notify_owner_transfer');
      return fromAccount + transferContent + targetName;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_LEAVE) {
      let leaveContent = getContext().resourceManager.getStringByNameSync('chat_team_notify_leave_title');
      return fromAccount + leaveContent.toString();
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_DISMISS) {
      let leaveContent = getContext().resourceManager.getStringByNameSync('chat_team_notify_dismiss_title');
      return fromAccount + leaveContent;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_UPDATE_TINFO) {
      let teamInfo = attachment.updatedTeamInfo
      let fromUser = chatUserInfo?.getChatUserShowName(fromAccount)
      let notifyContent = ''
      if (teamInfo?.name != undefined) {
        notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_name_update') + teamInfo.name
      } else if (teamInfo?.announcement != undefined) {
        notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_notice_update')
      } else if (teamInfo?.intro != undefined) {
        notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_intro_update')
      } else if (teamInfo?.avatar != undefined) {
        notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_avatar_update')
      } else if (teamInfo?.inviteMode != undefined) {
        notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_invitation_permission_update')
        if (teamInfo.inviteMode === V2NIMTeamInviteMode.V2NIM_TEAM_INVITE_MODE_ALL) {
          notifyContent = notifyContent + getContext().resourceManager.getStringByNameSync('chat_team_permission_all')
        } else {
          notifyContent =
            notifyContent + getContext().resourceManager.getStringByNameSync('chat_team_permission_manager')
        }
      } else if (teamInfo?.updateInfoMode != undefined) {
        notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_modify_resource_permission_update')
        if (teamInfo.updateInfoMode === V2NIMTeamUpdateInfoMode.V2NIM_TEAM_UPDATE_INFO_MODE_ALL) {
          notifyContent = notifyContent + getContext().resourceManager.getStringByNameSync('chat_team_permission_all')
        } else {
          notifyContent =
            notifyContent + getContext().resourceManager.getStringByNameSync('chat_team_permission_manager')
        }
      } else if (teamInfo?.chatBannedMode !== undefined) {
        fromUser = ''
        if (teamInfo.chatBannedMode == V2NIMTeamChatBannedMode.V2NIM_TEAM_CHAT_BANNED_MODE_UNBAN) {
          notifyContent = notifyContent + getContext().resourceManager.getStringByNameSync('chat_team_cancel_all_mute')
        } else {
          notifyContent = notifyContent + getContext().resourceManager.getStringByNameSync('chat_team_full_mute')
        }
      } else if (teamInfo?.agreeMode !== undefined) {
        // 入群邀请需同意设置变更
        if (teamInfo.agreeMode === V2NIMTeamAgreeMode.V2NIM_TEAM_AGREE_MODE_AUTH) {
          notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_agree_mode_on')
        } else {
          notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_agree_mode_off')
        }
      } else if (teamInfo?.joinMode !== undefined) {
        // 入群审核设置变更
        if (teamInfo.joinMode === V2NIMTeamJoinMode.V2NIM_TEAM_JOIN_MODE_FREE) {
          notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_join_mode_off')
        } else {
          notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_join_mode_on')
        }
      } else if (teamInfo?.serverExtension !== undefined) {
        let extensionObj: object | null = null
        try {
          extensionObj = JSON.parse(teamInfo.serverExtension) as object | null
        } catch (_e) {
          // Ignore malformed extensions and keep the default notification content
        }
        if (extensionObj != null && extensionObj[keyExtensionLastOptType] == keyExtensionAtAll) {
          if (extensionObj[keyExtensionAtAll] === typeExtensionAllowAll) {
            notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_at_permission_all_tips')
          } else {
            notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_at_permission_manager_tips')
          }
        } else if (extensionObj != null && extensionObj[keyExtensionLastOptType] == keyExtensionSticky) {
          // 置顶/取消置顶消息通知
          let stickyObj = extensionObj[keyExtensionSticky] as object
          if (stickyObj && (stickyObj['operation'] as number) === typeExtensionStickyAdd) {
            notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_top_sticky_tips')
          } else {
            notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_un_top_sticky_tips')
          }
        } else if (extensionObj != null && extensionObj[keyExtensionLastOptType] == keyExtensionTopSticky) {
          // 置顶权限变更通知
          if (extensionObj[keyExtensionTopSticky] === typeExtensionAllowAll) {
            notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_top_permission_all_tips')
          } else {
            notifyContent = getContext().resourceManager.getStringByNameSync('chat_team_top_permission_manager_tips')
          }
        }

      }
      return fromUser + notifyContent;
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_ADD_MANAGER) {
      return targetName + getContext().resourceManager.getStringByNameSync('chat_team_appoint_manager');
    } else if (attachment.type == V2NIMMessageNotificationType.V2NIM_MESSAGE_NOTIFICATION_TYPE_TEAM_REMOVE_MANAGER) {
      return targetName + getContext().resourceManager.getStringByNameSync('chat_team_removed_manager');
    }
  }
  return '';
}

export function getPinMessagesTips(messageInfo: NIMMessageInfo | undefined, chatUserInfo: ChatInfo | undefined): string {
  if (messageInfo == null) {
    return getContext().resourceManager.getStringByNameSync('chat_pin_message_tips', '');
  }
  return getContext().resourceManager.getStringByNameSync('chat_pin_message_tips',
    getPinMessageOperatorName(messageInfo, chatUserInfo));
}

export function getPinMessageOperatorName(messageInfo: NIMMessageInfo, chatUserInfo: ChatInfo | undefined): string {
  if (messageInfo.pinInfo == null) {
    return ''
  }

  if (messageInfo.pinInfo.operatorId == ChatKitClient.getLoginUserId()) {
    return getContext().resourceManager.getStringByNameSync('chat_current_user_name')
  }

  if (chatUserInfo !== undefined) {
    return chatUserInfo?.getChatUserShowName(messageInfo.pinInfo?.operatorId)
  }

  return ''
}

// 获取消息高度，单位为VP
export function measureMessageHeight(uicontext: UIContext, messageInfo: NIMMessageInfo | undefined): number {
  let messageHeight = ChatConst.messageLineHeight;
  if (messageInfo?.getMessageType() === V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
    // 文本消息体最大宽度，单位为VP
    let lineWidth = DeviceUtils.getMessageLineWidth();
    let textSize = uicontext.getMeasureUtils().measureTextSize({
      textContent: translateEmojiText(messageInfo?.message.text ?? ''),
      fontSize: ChatConst.messageTextFontSize,
      constraintWidth: px2vp(lineWidth),
      lineHeight: ChatConst.textLineHeight
    });
    messageHeight = px2vp(textSize.height as number)
    if (messageHeight < ChatConst.textLineHeight) {
      messageHeight = ChatConst.textLineHeight
    }
    messageHeight = messageHeight + (ChatConst.messageLineHeight - ChatConst.textLineHeight)
    if (messageInfo.isReplyMsg) {
      messageHeight = messageHeight + ChatConst.textLineHeight;
    }
  } else if (messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
    messageHeight = ChatConst.mapMessageHeight;
  } else if (messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE ||
    messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    messageHeight = getImageHeight(messageInfo);
  } else if (messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
    messageHeight = ChatConst.fileMessageWidth;
  } else if (messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
    messageHeight = ChatConst.messageLineHeight;
  } else if (messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
    messageHeight = ChatConst.messageLineHeight;
  } else if (messageInfo?.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM) {
    if (messageInfo.isMergeMsg) {
      // 文本消息体最大宽度，单位为VP
      // 文本消息体最大宽度，单位为VP
      let lineWidth = DeviceUtils.getMessageLineWidth();
      let textSize = uicontext.getMeasureUtils().measureTextSize({
        textContent: messageInfo.mergedContent,
        fontSize: ChatConst.messageTextFontSize,
        constraintWidth: px2vp(lineWidth),
        lineHeight: ChatConst.textLineHeight,
      });
      let viewHeight = px2vp(textSize.height as number) + ChatConst.mergedMessageMinHeight
      if (viewHeight > ChatConst.mergedMessageHeight) {
        viewHeight = ChatConst.mergedMessageHeight
      }
      messageHeight = viewHeight
    }
  }
  // 群消息需要展示发送者昵称，所有高度增加
  // if (messageInfo?.message.conversationType !== V2NIMConversationType.V2NIM_CONVERSATION_TYPE_P2P
  //   && (messageInfo?.isMergeDetailMsg || messageInfo?.isReceiveMessage())) {
  //   messageHeight = messageHeight + ChatConst.textLineHeight;
  // }

  // 需要展示发送消息时间的，高度增加
  // if (messageInfo?.getMessageTime() != null) {
  //   messageHeight = messageHeight + 10
  // }

  // if (messageInfo?.isPinMsg) {
  //   messageHeight = messageHeight + 30
  // }
  return messageHeight;
}

// 获取消息高度，单位为VP
export function measureTextHeight(uicontext: UIContext, text: string, maxLines: number): number {
  let messageHeight = ChatConst.messageLineHeight;
  // 文本消息体最大宽度，单位为VP
  let lineWidth = DeviceUtils.getMessageLineWidth();
  let textSize = uicontext.getMeasureUtils().measureTextSize({
    textContent: text,
    fontSize: ChatConst.messageTextFontSize,
    constraintWidth: px2vp(lineWidth),
    lineHeight: ChatConst.textLineHeight,
  });
  let viewHeight = px2vp(textSize.height as number) + (ChatConst.messageLineHeight - ChatConst.textLineHeight)
  messageHeight = viewHeight
  return messageHeight;
}

// 将文本消息中的Emoji表情进行转换，将表情文案裁剪，保证裁剪之后的文本计算的宽度符合实际表情展示
// [惊讶] 转换成表情之后，实际宽度要少，所以按照测试，‘[惊讶][高兴]’ 转换为 ‘[惊高’ 计算高度满足表情图片高度
export function translateEmojiText(text: string): string {
  let inputString = text;
  let resultText = ''
  const pattern = /\[([^\]]+)\]/g;
  let finish = false;
  let lastMatchIndex = 0;
  let emojiLength = 0;
  while (finish == false) {
    let match = pattern.exec(inputString)
    if (match !== null) {
      let tag = match[0];
      emojiLength++;
      if (emojiLength >= 2) {
        emojiLength = 0;
        resultText = resultText + inputString.substring(lastMatchIndex, match.index) + tag.substring(1, 2);
      } else {
        resultText = resultText + inputString.substring(lastMatchIndex, match.index) + tag.substring(0, 2);
      }
      lastMatchIndex = match.index + match[0].length;
    } else {
      finish = true;
      resultText = resultText + inputString.substring(lastMatchIndex, inputString.length);
    }
  }
  return resultText;
}

// 根据图片消息的尺寸，计算展示的宽度，单位为VP
export function getImageWidth(messageInfo: NIMMessageInfo): number {
  if (messageInfo.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
    let imageAttachment = messageInfo.message.attachment as V2NIMMessageImageAttachment;
    if (imageAttachment && imageAttachment.width) {
      return Math.min(imageAttachment.width, ChatConst.imageMessageWidth);
    }
  } else if (messageInfo.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    let videoAttachment = messageInfo.message.attachment as V2NIMMessageImageAttachment;
    if (videoAttachment && videoAttachment.width) {
      return Math.min(videoAttachment.width, ChatConst.imageMessageWidth);
    }
  }
  return ChatConst.imageMessageWidth;
}

// 根据图片消息的尺寸，计算展示的高度，单位为VP
export function getImageHeight(messageInfo: NIMMessageInfo): number {
  if (messageInfo.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
    let imageAttachment = messageInfo.message.attachment as V2NIMMessageImageAttachment;
    if (imageAttachment && imageAttachment.height) {
      if (imageAttachment.width >= ChatConst.imageMessageWidth) {
        return ChatConst.imageMessageWidth * imageAttachment.height / imageAttachment.width
      }
      return imageAttachment.height;
    }
  } else if (messageInfo.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    let videoAttachment = messageInfo.message.attachment as V2NIMMessageImageAttachment;
    if (videoAttachment && videoAttachment.height) {
      if (videoAttachment.width >= ChatConst.imageMessageWidth) {
        return ChatConst.imageMessageWidth * videoAttachment.height / videoAttachment.width
      }
      return videoAttachment.height;
    }
  }
  return ChatConst.imageMessageHeight;
}

// 获取语音消息的展示图标，根据语音消息的发送或者接受展示不同的图标
export function getAudioMessageIcon(messageInfo: NIMMessageInfo): Resource {
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
    if (messageInfo.isReceiveMessage()) {
      return $r('app.media.ic_chat_audio_receive')
    }
  }
  return $r('app.media.ic_chat_audio_send')
}

// 获取语音消息的展示时间，根据语音消息的长度计算，单位为秒
export function getAudioMessageText(messageInfo: NIMMessageInfo): string {
  let result = 0;
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
    let audioAttachment = messageInfo.message.attachment as V2NIMMessageAudioAttachment;
    if (audioAttachment != null) {
      let duration = audioAttachment.duration != null ? audioAttachment.duration : 0;
      result = Math.floor(duration / 1000);
    }
  }
  return result + " s"
}

// 计算语音消息的宽度，根据语音消息的长度计算
// 最长230
export function getAudioMessageWidth(messageInfo: NIMMessageInfo): number {
  let result = 58;
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
    let audioAttachment = messageInfo.message.attachment as V2NIMMessageAudioAttachment;
    if (audioAttachment != null) {
      let duration = audioAttachment.duration != null ? audioAttachment.duration : 0;
      result += duration / 100;
    }
  }
  if (result > 230) {
    result = 230;
  }
  return result;
}

// 文件消息展示图标，根据文件消息类型展示不同的图标
export function getFileMessageIcon(messageInfo: NIMMessageInfo): Resource {
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
    let fileAttachment = messageInfo.message.attachment as V2NIMMessageFileAttachment;
    let fileIcon = $r('app.media.ic_chat_file_unknown')
    let fileType = fileAttachment.ext
    if (fileType == undefined) {
      fileType = FileUtils.getFileExtension(fileAttachment.name ?? '')
    }
    // 发送端可能给出大写的扩展名（如 web 发的 JPG），统一小写后再匹配图标
    fileType = fileType?.toLowerCase()

    if (fileType !== undefined) {
      if (fileType.includes('doc')) {
        fileIcon = $r('app.media.ic_chat_file_word')
      } else if (fileType.includes('xls') || fileType.includes('xlsx') || fileType.includes('csv')) {
        fileIcon = $r('app.media.ic_chat_file_excel')
      } else if (fileType.includes('ppt')) {
        fileIcon = $r('app.media.ic_chat_file_ppt')
      } else if (fileType.includes('jpg') || fileType.includes('png') || fileType.includes('jpeg')
        || fileType.includes('tiff') || fileType.includes('gif')) {
        fileIcon = $r('app.media.ic_chat_file_image')
      } else if (fileType.includes('zip') || fileType.includes('7z') || fileType.includes('tar')
        || fileType.includes('rar')) {
        fileIcon = $r('app.media.ic_chat_file_rar')
      } else if (fileType.includes('pdf') || fileType.includes('rtf')) {
        fileIcon = $r('app.media.ic_chat_file_ppt')
      } else if (fileType.includes('mp4') || fileType.includes('avi') || fileType.includes('wmv')
        || fileType.includes('mov') || fileType.includes('asf') || fileType.includes('flv') || fileType.includes('f4v')
        || fileType.includes('rmvb') || fileType.includes('rm') || fileType.includes('3gp')) {
        fileIcon = $r('app.media.ic_chat_file_video')
      } else if (fileType.includes('mp3') || fileType.includes('aac') || fileType.includes('wav')
        || fileType.includes('wma') || fileType.includes('flac')) {
        fileIcon = $r('app.media.ic_chat_file_mp3')
      } else if (fileType.includes('jpg') || fileType.includes('png') || fileType.includes('jpeg')
        || fileType.includes('tiff') || fileType.includes('gif')) {
        fileIcon = $r('app.media.ic_chat_file_image')
      } else if (fileType.includes('txt')) {
        fileIcon = $r('app.media.ic_chat_file_txt')
      } else {
        fileIcon = $r('app.media.ic_chat_file_other')
      }
    }

    return fileIcon
  }
  return $r('app.media.ic_chat_file_other')
}

// 获取文件消息，发送文件名称
export function getFileMessageName(messageInfo: NIMMessageInfo): string {
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
    let fileAttachment = messageInfo.message.attachment as V2NIMMessageFileAttachment;
    if (fileAttachment != null) {
      return fileAttachment.name != null ? fileAttachment.name : ''
    }
  }
  return '';
}

// 计算文件消息的大小
export function getFileMessageSize(messageInfo: NIMMessageInfo): string {
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
    let fileAttachment = messageInfo.message.attachment as V2NIMMessageFileAttachment;
    if (fileAttachment != null) {
      let size = fileAttachment.size != null ? fileAttachment.size : 0;
      return FileUtils.formatFileSize(size)
    }
  }
  return '';
}

// 计算文件消息的大小
export function getCallMessageText(messageInfo: NIMMessageInfo): string | Resource {
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
    let callAttachment = messageInfo.message.attachment as V2NIMMessageCallAttachment;
    if (callAttachment != null) {
      let status = callAttachment.status;
      if (status == 1) {
        let durations = callAttachment.durations
        if (durations.length > 0) {
          let time = durations[0].duration
          let timeStr = DateUtils.formatCallTime(time)
          return getContext().resourceManager.getStringByNameSync('chat_msg_call_completed') + timeStr
        }
        return $r('app.string.chat_msg_call_completed')
      } else if (status == 2) {
        return $r('app.string.chat_msg_call_canceled')
      } else if (status == 3) {
        return $r('app.string.chat_msg_call_refused')
      } else if (status == 4) {
        return $r('app.string.chat_msg_call_timeout')
      } else if (status == 5) {
        return $r('app.string.chat_msg_call_busy')
      }
    }
  }
  return $r('app.string.chat_msg_call_completed');
}

// 计算文件消息的大小
export function getCallMessageIcon(messageInfo: NIMMessageInfo): Resource {
  if (messageInfo.getMessageType() === V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
    let callAttachment = messageInfo.message.attachment as V2NIMMessageCallAttachment;
    if (callAttachment.type === 2) {
      return $r('app.media.ic_chat_call_video')
    } else {
      return $r('app.media.ic_chat_call_audio')
    }
  }
  return $r('app.media.ic_chat_call_audio');
}

export function parseMessageText(text?: string): Array<NEEmojiParseResult> | undefined {
  let result: Array<NEEmojiParseResult> | undefined = undefined
  if (text !== undefined) {
    result = NEEmojiManager.instance.parseEmojiText(text);
  }

  return result;
}

/**
 * 获取@标识
 * @param startIndex
 * @param text
 * @param extension
 * @returns
 */
export function getAitNodes(startIndex: number, text: string, extension?: string): ChatAitNode[] {
  let segments: ChatAitNode[] = []
  let aitModel = getAitModelFromJson(extension)
  if (aitModel) {
    aitModel.aitBlocks.forEach((value, key) => {
      if (value.segments) {
        for (let segment of value.segments) {
          if (segment.start >= startIndex
            && segment.start < startIndex + text.length) {
            // 计算 segment 在当前 text 中的位置
            const segmentStartInText = segment.start - startIndex
            const segmentEndInText = segment.end - startIndex

            // 边界检查，确保索引在有效范围内
            if (segmentStartInText >= 0 && segmentEndInText <= text.length && segmentStartInText < segmentEndInText) {
              let actualText = text.substring(segmentStartInText, segmentEndInText + 1)
              if (actualText.trim() !== value.text.trim()) {
                actualText = text.substring(segmentStartInText, segmentEndInText)
              }

              // 验证 @ 标记的文本与消息实际内容是否匹配（去除首尾空格后比较）
              if (actualText.trim() === value.text.trim()) {
                let node: ChatAitNode = {
                  // 渲染用消息正文里的实际片段，扩展文案少一个分隔空格时不会把这个字符吞掉
                  text: actualText,
                  segment: {
                    start: segment.start,
                    end: segment.start + actualText.length - 1,
                    broken: segment.broken
                  },
                  account: key
                }
                segments.push(...[node])
              }
            }
          }
        }
      }
    })
  }
  let aitNodes: ChatAitNode[] = []
  if (segments.length > 0) {
    segments.sort((a, b) => (a.segment?.start ?? 0) - (b.segment?.start ?? 0))
    let lastStartIndex = startIndex
    let endIndex = 0
    for (let index = 0; index < segments.length; index++) {
      let segment = segments[index]
      if (lastStartIndex < (segment.segment?.start ?? 0)) {
        let textNode: ChatAitNode = {
          text: text.substring(lastStartIndex - startIndex, (segment.segment?.start ?? 0) - startIndex)
        }
        aitNodes.push(...[textNode])
      }
      aitNodes.push(...[segment])
      lastStartIndex = (segment.segment?.end ?? lastStartIndex) + 1
      endIndex = segment.segment?.end ?? 0
    }
    //添加最后非@的Text
    // 使用 lastStartIndex 而不是 endIndex，因为 lastStartIndex 已经考虑了 @节点 后面的空格
    if (lastStartIndex < startIndex + text.length) {
      let textNode: ChatAitNode = {
        text: text.substring(lastStartIndex - startIndex)
      }
      aitNodes.push(...[textNode])
    }
  } else {
    let textNode: ChatAitNode = {
      text: text
    }
    aitNodes.push(...[textNode])
  }
  return aitNodes
}

export function buildAitDisplayText(text?: string, extension?: string): string {
  const sourceText = text ?? ''
  const aitModel = getAitModelFromJson(extension)
  if (!aitModel || aitModel.aitBlocks.size <= 0) {
    return sourceText
  }

  let prefix = ''
  const segments: ChatAitNode[] = []
  aitModel.aitBlocks.forEach((value, key) => {
    value.segments.forEach((segment) => {
      if (!segment.broken) {
        const duplicate = segments.some((item) =>
          item.account === key &&
          item.text === value.text &&
          item.segment?.start === segment.start)
        if (duplicate) {
          return
        }
        segments.push({
          text: value.text,
          segment: segment,
          account: key
        })
      }
    })
  })
  segments.sort((a, b) => (a.segment?.start ?? 0) - (b.segment?.start ?? 0))

  for (const node of segments) {
    const segment = node.segment
    if (!segment || segment.start !== prefix.length) {
      break
    }
    prefix += node.text
  }

  if (prefix.length <= 0 || sourceText.startsWith(prefix) || sourceText.startsWith(prefix.trimEnd())) {
    return sourceText
  }
  return prefix + sourceText
}

export function extractAitAccountIds(extension?: string): string[] {
  const aitModel = getAitModelFromJson(extension)
  if (!aitModel) {
    return []
  }
  const accountIds: string[] = []
  aitModel.aitBlocks.forEach((_value, key) => {
    if (key !== accountAll && !accountIds.includes(key)) {
      accountIds.push(key)
    }
  })
  return accountIds
}

export function parseText(msgText: string): Array<NEEmojiParseResult> | undefined {
  let text = msgText?.trimStart().trimEnd();
  let result: Array<NEEmojiParseResult> | undefined = undefined
  if (text !== undefined) {
    result = NEEmojiManager.instance.parseEmojiText(text);
  }

  return result;
}

export function getVideoMessageUrl(messageInfo: NIMMessageInfo): string {
  let urlResult = ''
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    let videoAttachment = messageInfo.message.attachment as V2NIMMessageVideoAttachment;
    if (videoAttachment != null) {
      urlResult = makeVideoThumbUrl(videoAttachment.url);
    }
  }
  Logger.debug('ChatKitUI', 'netease getVideoMessageUrl:', urlResult)
  return urlResult
}

// 获取本地视频消息首帧
export async function getVideoMessageThumbnail(messageInfo: NIMMessageInfo) {
  if (messageInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    let videoAttachment = messageInfo.message.attachment as V2NIMMessageVideoAttachment;
    if (videoAttachment != null) {
      if (videoAttachment.path !== undefined) {
        if (fs.accessSync(videoAttachment.path)) {
          const uri = fileUri.getUriFromPath(videoAttachment.path)
          // 打开文件
          let file = fs.openSync(uri)
          let avImageGenerator: media.AVImageGenerator | undefined = undefined

          try {
            // 创建AVImageGenerator对象
            avImageGenerator = await media.createAVImageGenerator()
            // 设置fdSrc
            avImageGenerator.fdSrc = file

            // 初始化入参
            let timeUs = 0
            let queryOption = media.AVImageQueryOptions.AV_IMAGE_QUERY_NEXT_SYNC

            // 获取缩略图（promise模式）
            return await avImageGenerator.fetchFrameByTime(timeUs, queryOption, {
              width: videoAttachment.width,
              height: videoAttachment.height
            })
          } finally {
            // 成功与失败都必须释放：失败分支曾同时泄漏 generator 与 fd
            if (avImageGenerator !== undefined) {
              avImageGenerator.release()
            }
            fs.closeSync(file)
          }
        }
      }
    }
  }
  return undefined
}

export function makeVideoThumbUrl(url: string | undefined): string {
  if (url === undefined) {
    return '';
  }
  const connectChar: string = url.includes("?") ? "&" : "?";
  return url + connectChar + 'vframe=1';
}

export function getMessageAttachmentPath(msg: NIMMessageInfo): string {
  let filePath = '';
  if (msg.message.attachment as V2NIMMessageFileAttachment) {
    let fileAttachment = msg.message.attachment as V2NIMMessageFileAttachment;
    if (fileAttachment.path !== undefined) {
      filePath = fileAttachment.path;
    } else {
      let subDir = ''
      if (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
        subDir = '/image/'
      } else if (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
        subDir = '/video/'
      } else if (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
        subDir = '/file/'
      } else if (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
        subDir = '/audio/'
      }
      let fileExt = fileAttachment.ext
      if (fileExt !== undefined && !fileExt.startsWith('.')) {
        fileExt = '.' + fileExt
      }
      let dirPath = DeviceUtils.rootDirPath + subDir
      fs.mkdir(dirPath)
      filePath = DeviceUtils.rootDirPath + subDir + msg.message.messageClientId + fileExt
    }
  }
  Logger.debug('ChatKitUI', 'netease getMessageAttachmentPath:', filePath)
  return filePath;
}


export function getFileMessageAttachmentName(msg: NIMMessageInfo): string {
  let fileName = '';
  if (msg.message.attachment as V2NIMMessageFileAttachment) {
    let fileAttachment = msg.message.attachment as V2NIMMessageFileAttachment;
    fileName = fileAttachment.name ?? ''
  }
  Logger.debug('ChatKitUI', 'netease getFileMessageAttachmentName:', fileName)
  return fileName;
}

export function getFileMessageAttachmentExt(msg: NIMMessageInfo): string {
  let fileExt = '';
  if (msg.message.attachment as V2NIMMessageFileAttachment) {
    let fileAttachment = msg.message.attachment as V2NIMMessageFileAttachment;
    fileExt = fileAttachment.ext ?? ''
    if (fileExt !== undefined && !fileExt.startsWith('.')) {
      fileExt = '.' + fileExt
    }
  }
  Logger.debug('ChatKitUI', 'netease getFileMessageAttachmentExt:', fileExt)
  return fileExt;
}

// 移除消息扩展字段中的 回复、@
/// - Parameter forwardMessage: 消息
export function clearForwardAtMark(forwardMessage: V2NIMMessage) {
  // 回复 thread 方案
  if (forwardMessage.threadReply) {
    forwardMessage.threadReply = undefined
  }

  if (forwardMessage.serverExtension) {
    try {
      let remoteExt = JSON.parse(forwardMessage.serverExtension) as object
      if (remoteExt) {
        remoteExt[aitKey] = undefined
        remoteExt[keyReplyMsgKey] = undefined
      }
      forwardMessage.serverExtension = JSON.stringify(remoteExt)
    } catch (err) {
      Logger.error('ChatKitUI', err)
    }
  }
}

/// 获取消息外显文案
/// - Parameter message: 消息
/// - Returns: 外显文案
export function contentOfMessage(message: V2NIMMessage): string {
  const resourceManager = getContext().resourceManager
  switch (message.messageType) {
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT:
      return message.text ?? ''
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE:
      return resourceManager.getStringSync($r('app.string.imageMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO:
      return resourceManager.getStringSync($r('app.string.audioMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO:
      return resourceManager.getStringSync($r('app.string.videoMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION:
      return resourceManager.getStringSync($r('app.string.locationMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE:
      return resourceManager.getStringSync($r('app.string.fileMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_NOTIFICATION:
      return resourceManager.getStringSync($r('app.string.notificationMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_TIPS:
      return resourceManager.getStringSync($r('app.string.tipMessageType').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL:
      if (message.attachment) {
        const messageAttachment = message.attachment as V2NIMMessageCallAttachment
        if (messageAttachment.type == 1) {
          return resourceManager.getStringSync($r('app.string.msg_type_rtc_audio').id)
        } else {
          return resourceManager.getStringSync($r('app.string.msg_type_rtc_video').id)
        }
      }
      // 无附件通话消息不能贯穿到 CUSTOM 分支；也需给出可读兜底文案，避免气泡空白
      return resourceManager.getStringSync($r('app.string.chat_msg_unknown_type').id)
    case V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM:
      if (message.attachment) {
        let type = CustomMessageUtils.typeOfCustomMessage(message.attachment)
        if (type === mergedMessageCustomType) {
          return '[' + resourceManager.getStringSync($r('app.string.chatHistoryBrief').id) + ']'
        } else if (type === multiLineMessageCustomType) {
          return getMultiLinePreviewFromAttachment(message.attachment)
        }
      }
      return resourceManager.getStringSync($r('app.string.chat_msg_unknown_type').id)
  }
  return message.text ?? resourceManager.getStringSync($r('app.string.chatMessageNonsupportType').id)
}

/**
 * 序列化文件的头部，占一行
 *
 * @param version 文件格式版本
 * @param message_count 消息数目
 * @return 头部字符串
 */
function buildHeader(version: number, messageCount: number): string {
  const obj: Record<string, Object> = {};
  obj['version'] = version
  obj['terminal'] = 3
  obj['sdk_version'] = IM_ELITE_SDK_VERSION_HUMAN
  obj['message_count'] = messageCount
  return JSON.stringify(obj);
}

/**
 * 把需要进行上传的数据 按照约定的“数据字段字典”转换后的json格式字符串，每条记录一行，存储在文本文件中，并从第二行开始存储(因为第一行存的是head信息)
 *
 * @param msgList 要合并的消息列表
 * @return 合并后的字符串
 */
function buildBody(msgList: V2NIMMessage[], chatInfo: ChatInfo): [string, Record<string, Object>[]] {
  // 分隔符
  const enter = "\n";
  if (msgList.length === 0) {
    return ["", []];
  }
  // 序列化结果
  let stringBuilder = "";
  // 摘要信息
  const abstracts: Record<string, Object>[] = [];

  for (let index = 0; index < msgList.length; index++) {
    const msg = msgList[index];
    // 移除扩展字段中的 回复、@ 信息
    let oldRemoteExt = msg.serverExtension
    clearForwardAtMark(msg)

    // 保存消息昵称和头像
    // 传消息对象而非 senderId：数字人（AI）回复的 senderId 是触发方，展示身份要看 aiConfig.accountId，
    // 只传 senderId 会让合并转发详情把发送者显示成 @ 数字人的人
    let senderNick = chatInfo.getChatUserShowName(msg, false, false) // 昵称不取备注和群昵称
    if (msg.serverExtension) {
      let remoteExt = JSON.parse(msg.serverExtension) as object
      if (remoteExt) {
        remoteExt[mergedMessageNickKey] = senderNick
        remoteExt[mergedMessageAvatarKey] =
          chatInfo.getChatUserAvatarUrl(msg) ?? chatInfo.getChatUserAvatarName(msg)
        msg.serverExtension = JSON.stringify(remoteExt)
      }
    } else {
      const remoteExt: Record<string, Object> = {};
      remoteExt[mergedMessageNickKey] = senderNick
      remoteExt[mergedMessageAvatarKey] =
        chatInfo.getChatUserAvatarUrl(msg) ?? chatInfo.getChatUserAvatarName(msg)
      msg.serverExtension = JSON.stringify(remoteExt)
    }

    // 摘要信息
    if (index < 3) {
      let content = contentOfMessage(msg)
      abstracts.push({
        "senderNick": senderNick,
        "content": content,
        "userAccId": msg.senderId
      })
    }

    stringBuilder += enter + ChatKitClient.nim.messageConverter.messageSerialization(msg)

    // 恢复扩展字段中的 回复、@ 信息
    msg.serverExtension = oldRemoteExt
  }
  return [stringBuilder.substring(enter.length), abstracts];
}

/**
 * 创建合并转发消息体内容
 *
 * @param messages
 * @return
 */
export async function createForwardMessageListFileDetail(messages: V2NIMMessage[], chatInfo: ChatInfo,
  depth: number): Promise<V2NIMMessage | undefined> {
  if (!messages || messages.length === 0) {
    return undefined;
  }
  const conversationId = messages[0].conversationId;
  if (!conversationId) {
    return undefined;
  }
  const msgList: V2NIMMessage[] = [];
  for (const msg of messages) {
    if (conversationId !== msg.conversationId) {
      continue;
    }
    if (
      msg.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_NOTIFICATION ||
        msg.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_AVCHAT ||
        msg.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_ROBOT
    ) {
      continue;
    }
    msgList.push(msg);
  }

  let multiForwardMsg = buildHeader(0, msgList.length) + "\n" + buildBody(msgList, chatInfo)[0];
  let data = systemDateTime.getTime()
  let fileName = multiForwardFileName + '_' + data
  let cacheDir = getContext().cacheDir
  let filePath = cacheDir + "/" + fileName

  try {
    // 新建并打开文件
    // 异步写入：合并转发内容可能很大，同步写会阻塞 UI 线程
    let file = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
    try {
      await fs.write(file.fd, multiForwardMsg);
    } finally {
      await fs.close(file);
    }

    // 上传文件
    let fileTask = StorageRepo.createUploadFileTask({
      filePath: filePath,
      sceneName: "nim_default_im"
    })

    if (fileTask) {
      const data: Record<string, Object> = {}
      const url = await StorageRepo.uploadFile(fileTask, () => {
      })
      if (!url) {
        // 上传结果为空时不能继续生成消息：否则会发出缺 url 的合并转发，接收方打不开
        Logger.error('ChatKitUI', 'netease merge forward upload failed, empty url')
        return undefined
      }
      data["url"] = url
      if (fs.accessSync(filePath)) {
        const md5 = await Hash.hash(filePath, "md5")
        data["md5"] = md5.toLowerCase()
      }
      data["sessionId"] = ChatKitClient.nim.conversationIdUtil.parseConversationTargetId(chatInfo.conversationId)
      data["depth"] = depth
      data["abstracts"] = buildBody(msgList, chatInfo)[1]
      // 合并转发消息标题：群聊使用群名称，P2P使用对方昵称（不带备注名，因为转发给其他人时接收方看不到发送方的好友备注）
      const conversationType = ChatKitClient.nim.conversationIdUtil.parseConversationType(chatInfo.conversationId)
      let sessionName: string | undefined
      if (conversationType === V2NIMConversationType.V2NIM_CONVERSATION_TYPE_TEAM ||
        conversationType === V2NIMConversationType.V2NIM_CONVERSATION_TYPE_SUPER_TEAM) {
        // 群聊/超大群：使用群名称，不能落到 else 分支把 teamId 当会话名
        sessionName = chatInfo.conversationName
      } else {
        // P2P：使用对方的昵称
        sessionName = chatInfo.getChatUserShowName(chatInfo.targetId, false, false)
      }
      if (sessionName) {
        data["sessionName"] = sessionName
      } else if (chatInfo.conversationName) {
        data["sessionName"] = chatInfo.conversationName
      }

      const jsonData: Record<string, Object> = {}
      jsonData["data"] = data
      jsonData["messageType"] = "custom"
      jsonData["type"] = mergedMessageCustomType

      let text = `[${getContext().resourceManager.getStringByNameSync('chatHistoryBrief')}]`
      if (messages.length > 0 && messages[0] && messages[0].text) {
        text += messages[0].text // 把合并消息的第一条内容的 text 放在合并后消息里面
      }
      let rawAttach = JSON.stringify(jsonData)
      let mergeMessage = ChatRepo.createCustomMessage(text, rawAttach)
      return mergeMessage
    }
    return undefined
  } catch (err) {
    Logger.error('ChatKitUI', err)
    NECommonUtils.showToast($r('app.string.chat_multi_forward_failed'))
    return undefined
  } finally {
    // 上传结束（成功 / 失败 / 提前返回）统一删除临时文件，避免留在 cacheDir
    try {
      if (fs.accessSync(filePath)) {
        fs.unlinkSync(filePath)
      }
    } catch (unlinkErr) {
      Logger.warn('ChatKitUI', 'netease unlink forward temp file failed', JSON.stringify(unlinkErr))
    }
  }
}

/*
  获取消息的视频 url，用于视频查看器
 */
export function getMessageVideoUrl(msg: NIMMessageInfo, chatInfo?: ChatInfo): string | undefined {
  let path = getMessageAttachmentPath(msg)
  if (msg.message.sendingState === V2NIMMessageSendingState.V2NIM_MESSAGE_SENDING_STATE_SENDING) {
    if (path !== '' && fs.accessSync(path)) {
      return path
    }
  }

  if (msg.downloadProgress < 0) {
    if (path !== '' && fs.accessSync(path)) {
      return path
    } else {
      downloadAttachment(msg, path, chatInfo)
      return undefined
    }
  }
  return undefined
}

/*
 * 获取消息的视频宽高比
 */
export function getMessageVideoRatio(message?: NIMMessageInfo) {
  const attachment = message?.message.attachment as V2NIMMessageVideoAttachment
  if (attachment && attachment.height > 0) {
    return attachment.width / attachment.height
  }
  return 0
}

/**
 * 获取视频消息的时长（毫秒）
 */
export function getVideoDuration(message: NIMMessageInfo): number {
  if (message.getMessageType() === V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    const attachment = message.message.attachment as V2NIMMessageVideoAttachment
    if (attachment && attachment.duration) {
      return attachment.duration
    }
  }
  return 0
}

/**
 * 格式化视频时长为 mm:ss 格式
 * @param durationMs 时长（毫秒）
 * @returns 格式化后的时长字符串
 */
export function formatVideoDuration(durationMs: number): string {
  if (durationMs <= 0) {
    return '00:00'
  }
  const totalSeconds = Math.floor(durationMs / 1000)
  const minutes = Math.floor(totalSeconds / 60)
  const seconds = totalSeconds % 60
  const minutesStr = minutes < 10 ? `0${minutes}` : `${minutes}`
  const secondsStr = seconds < 10 ? `0${seconds}` : `${seconds}`
  return `${minutesStr}:${secondsStr}`
}

export async function downloadAttachment(msg: NIMMessageInfo, path: string, chatInfo?: ChatInfo) {
  if (msg.message.attachment as V2NIMMessageFileAttachment) {
    let fileAttachment = msg.message.attachment as V2NIMMessageFileAttachment;
    if (fileAttachment.url !== undefined) {
      msg.setDownloadProgress(1)
      try {
        await StorageRepo.downloadFile(fileAttachment.url, path, (progress: number) => {
          if (progress < 100) {
            chatInfo?.downloadProgressMap.set(msg.message.messageClientId, progress)
            msg.setDownloadProgress(progress)
          } else {
            if (progress == 100) {
              msg.setDownloadProgress(100)
            }
            msg.setDownloadProgress(-1)
            chatInfo?.downloadProgressMap.delete(msg.message.messageClientId)
          }
        }
        )
      } catch (err) {
        Logger.info('ChatKitUI', 'netease downloadAttachment', err)
        msg.setDownloadProgress(-1)
      }
    }
  }
}


/*
    获取消息列表中的图片url列表，并返回当前消息的图片的下标，用于图片查看器
   */
interface ImagePreviewEntry {
  message: NIMMessageInfo
  path: string
  index: number
  local: boolean
  uri: string
}

// 预览占位用的缩略图尺寸，与原实现保持一致
const PREVIEW_THUMB_SIZE: number = 350
// 同一张图可能被重复点开/多个入口同时预览，正在下载的路径不重复发起请求
const previewDownloadInFlight: Set<string> = new Set<string>()

/**
 * 预览的初始地址：本地已有原图就用 file://（解码时会应用 EXIF 方向），否则先用缩略图占位。
 */
function resolveImagePreviewEntry(msg: NIMMessageInfo | undefined): ImagePreviewEntry | undefined {
  if (msg === undefined || msg.message.messageType !== V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
    return undefined
  }
  const imageAttach: V2NIMMessageImageAttachment | undefined =
    msg.message.attachment as V2NIMMessageImageAttachment
  if (!imageAttach) {
    return undefined
  }
  const path: string = getMessageAttachmentPath(msg)
  if (path.length > 0 && fs.accessSync(path)) {
    return { message: msg, path, index: -1, local: true, uri: fileUri.getUriFromPath(path) }
  }
  let imageThumbUrl: string | undefined = undefined
  if (imageAttach.url) {
    imageThumbUrl = ChatKitClient.nim.storageUtil?.imageThumbUrl(imageAttach.url, PREVIEW_THUMB_SIZE)
  }
  if (imageThumbUrl === undefined) {
    return undefined
  }
  return { message: msg, path, index: -1, local: false, uri: imageThumbUrl }
}

/**
 * 先构建可立即渲染的模型（本地原图或缩略图），再后台按「当前图 → 左右邻图 → 其余」的顺序补下载原图。
 * 打开大图不再等下载，也不会让一次性并发下载把当前这张挤慢。
 */
interface ImagePreviewBuildResult {
  model: ImagesIndexModel;
  entries: ImagePreviewEntry[];
}

function buildImagePreviewModel(message: NIMMessageInfo | undefined, messages: NIMMessageInfo[],
  chatInfo?: ChatInfo): ImagePreviewBuildResult {
  const model: ImagesIndexModel = new ImagesIndexModel()
  const pending: ImagePreviewEntry[] = []
  messages.forEach((msg: NIMMessageInfo) => {
    const entry = resolveImagePreviewEntry(msg)
    if (entry === undefined) {
      return
    }
    entry.index = model.imageUrls.length
    model.imageUrls.push(entry.uri)
    // 本地原图也带上缓存缩略图：EXIF 转正期间先显示它，避免整块黑屏
    model.thumbPixelMaps.push(msg.cachedThumbPixelMap)
    model.thumbUris.push(entry.local ? '' : entry.uri)
    if (message !== undefined && msg.message.messageClientId === message.message.messageClientId) {
      model.currentIndex = entry.index
    }
    if (!entry.local) {
      pending.push(entry)
    }
  })
  schedulePreviewDownloads(model, pending, chatInfo)
  return { model, entries: pending }
}

/**
 * 按「当前图 → 左右邻图 → 其余」排序后串行下载，下载完成把对应位置替换成本地 file://。
 * 模型是 @ObservedV2/@Trace，替换会驱动查看器重渲染出原图。
 */
function schedulePreviewDownloads(model: ImagesIndexModel, entries: ImagePreviewEntry[],
  chatInfo?: ChatInfo): void {
  if (entries.length === 0) {
    return
  }
  const remaining: ImagePreviewEntry[] = entries.slice()
  const task = async (): Promise<void> => {
    while (remaining.length > 0) {
      // 每次都取「离当前浏览位置最近」的那张：滑动改变 currentIndex 后，
      // 下一张自然就换成新位置附近的图，等于把下载窗口跟着手指走。
      const nextEntry: ImagePreviewEntry = pickNearestEntry(remaining, model.currentIndex)
      const nextIndex: number = remaining.indexOf(nextEntry)
      if (nextIndex >= 0) {
        remaining.splice(nextIndex, 1)
      }
      await preparePreviewImage(nextEntry, model, chatInfo)
    }
  }
  task().catch((err: Error) => {
    Logger.info('ChatKitUI', 'preview download task failed |', err.message)
  })
}

function pickNearestEntry(entries: ImagePreviewEntry[], currentIndex: number): ImagePreviewEntry {
  let best: ImagePreviewEntry = entries[0]
  let bestDistance: number = Math.abs(best.index - currentIndex)
  for (const entry of entries) {
    const distance: number = Math.abs(entry.index - currentIndex)
    // 同距离时优先右侧，和「依次往两边补」的观感一致
    if (distance < bestDistance || (distance === bestDistance && entry.index > best.index)) {
      best = entry
      bestDistance = distance
    }
  }
  return best
}

/**
 * 占位缩略图地址要用 SDK 的能力解析（短链、已有 query、CDN 域名），
 * 直接拼 ?imageView&thumbnail 对部分链接会 400，预览就只剩黑底。
 */
async function preparePreviewImage(entry: ImagePreviewEntry, model: ImagesIndexModel,
  chatInfo?: ChatInfo): Promise<void> {
  try {
    const thumbUri: string = await entry.message.getImageThumbUrl()
    if (thumbUri.length > 0) {
      model.thumbUris[entry.index] = thumbUri
      if (!model.imageUrls[entry.index].startsWith('file://')) {
        model.imageUrls[entry.index] = thumbUri
      }
    }
  } catch (err) {
    Logger.info('ChatKitUI', 'preview thumb url resolve failed |', entry.message.getMessageClientId(), err)
  }
  await downloadPreviewImage(entry, model, chatInfo)
}

async function downloadPreviewImage(entry: ImagePreviewEntry, model: ImagesIndexModel,
  chatInfo?: ChatInfo): Promise<void> {
  if (entry.path.length === 0) {
    return
  }
  if (previewDownloadInFlight.has(entry.path)) {
    return
  }
  previewDownloadInFlight.add(entry.path)
  try {
    if (!fs.accessSync(entry.path)) {
      await downloadAttachment(entry.message, entry.path, chatInfo)
    }
    if (fs.accessSync(entry.path)) {
      model.imageUrls[entry.index] = fileUri.getUriFromPath(entry.path)
    }
  } catch (err) {
    // 预览下载失败保留缩略图，不影响其它图片继续下载
    Logger.info('ChatKitUI', 'preview download failed |', entry.message.getMessageClientId(), err)
  } finally {
    previewDownloadInFlight.delete(entry.path)
  }
}

export async function getMessageImageUrls(message?: NIMMessageInfo, chatInfo?: ChatInfo,
  messages?: NIMMessageInfo[]): Promise<ImagesIndexModel> {
  let messageList: NIMMessageInfo[] = []
  if (chatInfo) {
    messageList = chatInfo.msgList.getMessageList()
  } else if (messages !== undefined) {
    messageList = messages
  }
  const built: ImagePreviewBuildResult = buildImagePreviewModel(message, messageList, chatInfo)
  // 首帧用的地址必须是对的：临时占位地址对短链/带参数的图会 400，先黑一帧再换成正确缩略图
  await refineCurrentPreviewUri(built.model, built.entries)
  return built.model
}

/**
 * 只为「当前要展示的那张」解析真实缩略图地址（SDK 会处理短链与已有 query），
 * 其余图片交给后台任务按滑动顺序解析，避免打开时等一堆网络请求。
 */
async function refineCurrentPreviewUri(model: ImagesIndexModel, entries: ImagePreviewEntry[]): Promise<void> {
  const index = model.currentIndex
  if (index < 0 || index >= model.imageUrls.length) {
    return
  }
  // 左右邻页一起准备：滑动过去时也要"缩略图 + 圆圈"，不能等到滑到才解析/解码
  const targets: number[] = [index]
  if (index > 0) {
    targets.push(index - 1)
  }
  if (index + 1 < model.imageUrls.length) {
    targets.push(index + 1)
  }
  await Promise.all(targets.map((i: number) => preparePreviewThumbAt(model, entries, i)))
}

async function preparePreviewThumbAt(model: ImagesIndexModel, entries: ImagePreviewEntry[],
  index: number): Promise<void> {
  const current = model.imageUrls[index]
  if (current === undefined) {
    return
  }
  if (current.startsWith('file://')) {
    // 已下载的图直接出原图，不需要占位缩略图
    return
  }
  const entry: ImagePreviewEntry | undefined =
    entries.find((item: ImagePreviewEntry): boolean => item.index === index)
  if (entry === undefined) {
    return
  }
  const message: NIMMessageInfo = entry.message
  try {
    const thumbUri: string = await message.getImageThumbUrl()
    if (thumbUri.length > 0) {
      model.thumbUris[index] = thumbUri
      if (!model.imageUrls[index].startsWith('file://')) {
        model.imageUrls[index] = thumbUri
      }
    }
  } catch (err) {
    Logger.info('ChatKitUI', 'preview thumb url resolve failed |', message.getMessageClientId(), err)
  }
}

export async function getMessageImageUrl(message?: NIMMessageInfo, chatInfo?: ChatInfo): Promise<ImagesIndexModel> {
  const messageList: NIMMessageInfo[] = message === undefined ? [] : [message]
  const built: ImagePreviewBuildResult = buildImagePreviewModel(message, messageList, chatInfo)
  await refineCurrentPreviewUri(built.model, built.entries)
  return built.model
}

/**
 * 文件消息下载或打开
 * @param msg
 * @param context
 */
export async function downLoadAndOpenFile(msg: NIMMessageInfo, context: Context, chatInfo?: ChatInfo): Promise<void> {
  let path = getMessageAttachmentPath(msg)
  if (path === '') {
    return
  }
  try {
    await fs.stat(path)
  } catch (err) {
    const businessError = err as BusinessError
    Logger.error('ChatKitUI', "netease get file info failed with error message: " + businessError.message + ", error code: " + businessError.code)
    await downloadAttachment(msg, path, chatInfo)
    try {
      await fs.stat(path)
    } catch (downloadError) {
      Logger.error('ChatKitUI', 'netease downloaded file is unavailable', downloadError)
      NECommonUtils.showToast($r('app.string.chat_msg_download_tips'))
      return
    }
  }
  const uri = fileUri.getUriFromPath(path)
  const fileName = getFileMessageAttachmentName(msg)
  const fileExt = getFileMessageAttachmentExt(msg)
  openFileWithApp(uri, fileName, fileExt, context)
}

/**
 * 拼装合并消息内容
 * @param mergedAttachment
 */
export function getMergedMessageContent(mergedAttachment: MergedMessageAttachment): string {
  let content = ''
  if (mergedAttachment.abstracts) {
    for (let index = 0; index < mergedAttachment.abstracts.length; index++) {
      let abstract = mergedAttachment.abstracts[index]
      let sendNick = abstract.senderNick
      if (sendNick.length > 8) {
        let startIndex = 3
        let lastIndex = sendNick.length - 2
        let targetStr = sendNick.charAt(startIndex)
        let lastTargetStr = sendNick.charAt(lastIndex)
        // 判断是否为高位
        if (isCharacterEmoji(targetStr) && !isLastCharacterEmoji(targetStr)) {
          startIndex++
        }
        sendNick = sendNick.substring(0, startIndex + 1)
        sendNick = sendNick + "..."
        if (isLastCharacterEmoji(lastTargetStr)) {
          lastIndex++
        }
        sendNick = sendNick + abstract.senderNick.substring(lastIndex)
      }
      content += sendNick + ": "
      content += abstract.content
      if (index < mergedAttachment.abstracts.length - 1) {
        content += "\n"
      }
    }
  }
  return content
}

export function getReplyMessageTitle(msg: NIMMessageInfo, chatInfo: ChatInfo): string {
  return getContext().resourceManager.getStringByNameSync('chat_input_reply_text') +
  parseReplyMessageUserInfo(msg, chatInfo)
}

export function parseReplyMessageContent(msg: NIMMessageInfo, chatInfo: ChatInfo): string {
  let result: string = ''
  let nickName = sliceContent(chatInfo?.getChatUserShowName(msg.message), 8, true)
  result = nickName + ": "
  if (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
    result += sliceContent(msg.message.text, 30, false)
  } else {
    result += contentOfMessage(msg.message)
  }
  return result
}

export function parseReplyMessageUserInfo(msg: NIMMessageInfo, chatInfo: ChatInfo): string {
  let result: string = ''
  let nickName = sliceContent(chatInfo?.getChatUserShowName(msg.message), 8, true)
  result = nickName + ": "
  return result
}

export function getReplyMessageText(msg: NIMMessageInfo): string {
  let result: string = ''
  if (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
    result = msg.message.text ?? ''
  } else {
    result = contentOfMessage(msg.message)
  }
  return result
}

export function sliceMessageText(msgResult: Array<NEEmojiParseResult> | undefined,
  limit: number): Array<NEEmojiParseResult> {
  let size = 0
  let result: Array<NEEmojiParseResult> = []
  if (msgResult) {

    for (let index = 0; index < msgResult.length; index++) {
      const element = msgResult[index];
      if (element.text) {
        if (element.text.length + size < limit) {
          result.push(element)
          size = size + element.text.length
        } else if (element.text.length + size < limit + 5) {
          result.push(element)
          break
        } else {
          element.text = sliceContent(element.text, limit - size, false)
          result.push(element)
          break
        }
      } else if (element.emoji) {
        if (size + 1.5 < limit) {
          result.push(element)
          size = size + 1.5
        } else {
          break
        }
      }

    }
  }
  return result
}

/**
 * 插入消息发送失败提示
 * @param msg 发送失败的消息
 * @param err 失败信息
 */
export function sendMessageFailedTips(msg: V2NIMMessage, err: BusinessError, conversationId: string) {
  let text: string | undefined
  const resourceManager = getContext().resourceManager
  switch (err.code) {
    case V2NIMErrorCode.V2NIM_ERROR_CODE_ACCOUNT_IN_BLOCK_LIST:
      text = resourceManager.getStringSync($r('app.string.msg_send_failed_in_block').id)
      break
    case V2NIMErrorCode.V2NIM_ERROR_CODE_FRIEND_NOT_EXIST:
      text = resourceManager.getStringSync($r('app.string.msg_send_failed_no_friend').id) +
      resourceManager.getStringSync($r('app.string.msg_send_failed_friend_application').id)
      break
  }

  if (text) {
    const tipMessage = ChatRepo.createTipsMessage(text)
    const createTime = Date.now()
    ChatRepo.insertMessageToLocal(tipMessage, conversationId, ChatKitClient.getLoginUserId(),
      createTime)
  }
}

export function isSupportMessage(msgInfo: NIMMessageInfo): boolean {
  let result = false
  if (msgInfo.isServerAntiSpam) { // 被反垃圾就不支持
    result = false
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
    result = true
  } else if (msgInfo.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM) {
    // 合并转发消息 (type=101) 和富文本消息 (type=102) 都支持
    if (msgInfo.isMergeMsg || msgInfo.isMultiLineMsg) {
      result = true
    } else {
      result = false
    }
  } else {
    result = false
  }
  return result
}

/**
 * AI 错误码 → 用户友好提示文案
 * 对齐 Android MessageHelper.getAIErrorCodeMsg()
 */
export function getAIErrorCodeMsg(errorCode: number): Resource {
  switch (errorCode) {
    case AIErrorCode.AI_ERROR_TIPS_CODE:
      return $r('app.string.chat_ai_unsupported_format_tip')
    case AIErrorCode.V2NIM_ERROR_CODE_FAILED_TO_REQUEST_LLM:
      return $r('app.string.chat_ai_error_failed_request_to_the_llm')
    case AIErrorCode.V2NIM_ERROR_CODE_AI_MESSAGES_FUNCTION_DISABLED:
      return $r('app.string.chat_ai_error_ai_messages_function_disabled')
    case AIErrorCode.V2NIM_ERROR_CODE_IS_NOT_AI_ACCOUNT:
      return $r('app.string.chat_ai_error_not_an_ai_account')
    case AIErrorCode.V2NIM_ERROR_CODE_AI_ACCOUNT_BLOCKLIST_OPERATION_NOT_ALLOWED:
      return $r('app.string.chat_ai_error_cannot_blocklist_an_ai_account')
    case AIErrorCode.V2NIM_ERROR_CODE_PARAMETER_ERROR:
      return $r('app.string.chat_ai_error_parameter')
    case AIErrorCode.V2NIM_ERROR_CODE_ACCOUNT_NOT_EXIST:
    case AIErrorCode.V2NIM_ERROR_CODE_FRIEND_NOT_EXIST:
      return $r('app.string.chat_ai_error_user_not_exist')
    case AIErrorCode.V2NIM_ERROR_CODE_ACCOUNT_BANNED:
      return $r('app.string.chat_ai_error_user_banned')
    case AIErrorCode.V2NIM_ERROR_CODE_ACCOUNT_CHAT_BANNED:
      return $r('app.string.chat_ai_error_user_chat_banned')
    case AIErrorCode.V2NIM_ERROR_CODE_MESSAGE_HIT_ANTISPAM:
      return $r('app.string.chat_ai_error_message_hit_antispam')
    case AIErrorCode.V2NIM_ERROR_CODE_TEAM_MEMBER_NOT_EXIST:
      return $r('app.string.chat_ai_error_team_member_not_exist')
    case AIErrorCode.V2NIM_ERROR_CODE_TEAM_NORMAL_MEMBER_CHAT_BANNED:
      return $r('app.string.chat_ai_error_team_normal_member_chat_banned')
    case AIErrorCode.V2NIM_ERROR_CODE_TEAM_MEMBER_CHAT_BANNED:
      return $r('app.string.chat_ai_error_team_member_chat_banned')
    case AIErrorCode.V2NIM_ERROR_CODE_RATE_LIMIT:
      return $r('app.string.chat_ai_error_rate_limit_exceeded')
    default:
      return $r('app.string.chat_ai_error')
  }
}

export function isAIUnsupportedFormatTipText(text?: string): boolean {
  return text !== undefined && text.indexOf('AI messages must be of text') >= 0
}

/**
 * 获取 TIPS 消息提示内容，AI 错误码映射为用户友好文案
 * 对齐 Android MessageHelper.getTipsMessageContent()
 */
export function getTipsMessageContent(message: V2NIMMessage): ResourceStr {
  const errorCode = message.messageStatus?.errorCode
  if (errorCode !== undefined && errorCode !== 200) {
    const aiErrorMsg = getAIErrorCodeMsg(errorCode)
    // 如果错误码映射到了默认兜底文案，且原始 text 不为空，优先用原始 text
    if (aiErrorMsg.id !== $r('app.string.chat_ai_error').id) {
      return aiErrorMsg
    }
  }
  if (isAIUnsupportedFormatTipText(message.text)) {
    return $r('app.string.chat_ai_unsupported_format_tip')
  }
  return message.text ?? $r('app.string.chat_message_empty_tip_text')
}
