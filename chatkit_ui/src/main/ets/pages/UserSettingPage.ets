/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { Logger , RouteNames } from '@nimkit/common';
import {
  ChatKitClient,
  ContactRepo,
  ConversationRepo,
  LocalConversationRepo,
  ErrorUtils,
  IMKitConfigCenter,
  NEFriendUserCache,
  NEUserWithFriend,
  PersonSelectParam,
  TeamRepo
} from '@nimkit/chatkit'
import {
  AvatarColorUntil,
  AvatarItem,
  CommonAvatar,
  NavigationBackBuilder,
  ViewItemArrow,
  ViewItemBuilder,
  ViewItemSwitch
} from '@nimkit/common'
import { UserSettingViewModel } from '../viewmodel/UserSettingViewModel'
import { ChatBotSubSessionSettingParam } from '../model/ChatBotSubSessionParam'

@ComponentV2
export struct UserSettingPage {
  pathStack: NavPathStack = new NavPathStack()
  accountId?: string
  @Local fromBotSubSession: boolean = false
  @Local userWithFriend?: NEUserWithFriend
  viewModel: UserSettingViewModel = new UserSettingViewModel()
  getFirstItems(): ViewItemArrow[] {
    if (this.fromBotSubSession) {
      return []
    }
    const firstItems: ViewItemArrow[] = [
      {
        title: $r('app.string.search_chat_history'),
        itemHeight: 48,
        routerUrl: 'SearchFTSHistoryPage',
        rightIcon: $r('app.media.arrow_right')
      },
    ]
    if (IMKitConfigCenter.enablePin) {
      firstItems.unshift({
        title: $r("app.string.setting_pin"),
        itemHeight: 48,
        routerUrl: "PinMessagePage",
        rightIcon: $r('app.media.arrow_right')
      })
    }
    return firstItems
  }
  // 设置是否开启消息提醒
  setP2PNotify = async (isOpen: boolean) => {
    if (ErrorUtils.checkNetworkAndToast()) {
      try {
        await this.viewModel?.setP2PNotify(isOpen)
      } catch (err) {
        Logger.info('ChatKitUI', err)
      }
    }
  }
  // 设置是否聊天置顶
  stickTopConversation = async (isOpen: boolean) => {
    if (ErrorUtils.checkNetworkAndToast()) {
      try {
        await this.viewModel?.stickTopConversation(isOpen)
      } catch (err) {
        Logger.info('ChatKitUI', err)
      }
    }
  }
  // 设置 AI 数字人是否展示在会话列表顶部 AI 横栏
  switchPinAIUser = async (isOpen: boolean) => {
    if (ErrorUtils.checkNetworkAndToast()) {
      try {
        await this.viewModel?.switchPinAIUser(isOpen)
        this.updateSecondItems()
      } catch (err) {
        Logger.info('ChatKitUI', err)
      }
    }
  }
  @Local secondItems: ViewItemSwitch[] = []
  // 创建讨论组
  createDiscussion = async (selectedList: NEUserWithFriend[]) => {
    if (ErrorUtils.checkNetworkAndToast()) {
      const inviteeAccountIds: string[] = []
      selectedList.forEach((userWithFriend) => {
        if (userWithFriend.user?.accountId) {
          inviteeAccountIds.push(userWithFriend.user.accountId)
        }
      })
      if (this.viewModel?.accountId) {
        inviteeAccountIds.push(this.viewModel?.accountId)
      }

      try {
        const createTeamResult = await TeamRepo.createGroupTeam(inviteeAccountIds)

        // 新建讨论组的系统消息不应在首次进入聊天页时形成未读提示。
        if (createTeamResult?.team) {
          const conversationId = ChatKitClient.nim.conversationIdUtil.teamConversationId(createTeamResult.team.teamId)
          if (IMKitConfigCenter.enableLocalConversation) {
            await LocalConversationRepo.clearUnreadCountByIds([conversationId])
          } else {
            await ConversationRepo.clearUnreadCountByIds([conversationId])
          }
          this.pathStack.popToName('ChatP2PPage')
          this.pathStack.replacePathByName('ChatTeamPage', conversationId)
        }
      } catch (err) {
        Logger.info('ChatKitUI', err)
      }
    }
  }

  // 【＋】按钮点击事件
  onAddButtonClick() {
    this.pathStack.pushPath({
      name: RouteNames.PERSON_SELECT_PAGE,
      param: new PersonSelectParam(this.createDiscussion,
        [this.viewModel?.accountId],
        10,
        true)
    })
  }

  updateSecondItems() {
    const items: ViewItemSwitch[] = [
      {
        title: $r('app.string.setting_message_notify'),
        itemHeight: 48,
        isOpen: this.viewModel.isMessageNotify,
        switchChange: this.setP2PNotify
      }
    ]
    items.push({
      title: $r('app.string.setting_message_stick_top'),
      itemHeight: 48,
      isOpen: this.viewModel.isStickTop,
      switchChange: this.stickTopConversation
    })
    if (!this.fromBotSubSession && this.viewModel.canShowAIUserPinSwitch) {
      items.push({
        title: $r('app.string.chat_message_set_ai_pin'),
        itemHeight: 48,
        isOpen: this.viewModel.isAIUserPinned,
        switchChange: this.switchPinAIUser
      })
    }
    this.secondItems = items
  }

  async requestData() {
    const routeParams = this.pathStack.getParamByName('UserSettingPage') as Array<string | ChatBotSubSessionSettingParam>
    const pageParam: string | ChatBotSubSessionSettingParam = routeParams[0]
    let conversationId = ''
    if (typeof pageParam === 'string') {
      conversationId = pageParam
      this.fromBotSubSession = false
    } else {
      const settingParam = pageParam as ChatBotSubSessionSettingParam
      conversationId = settingParam.conversationId
      this.fromBotSubSession = settingParam.fromBotSubSession
    }
    this.viewModel.init(conversationId).then(() => {
      this.updateSecondItems()
    })

    const accountId = this.viewModel.accountId
    if (NEFriendUserCache.getInstance().isFriend(accountId)) {
      this.userWithFriend = NEFriendUserCache.getInstance().getFriendById(accountId)
    } else {
      try {
        const users = await ContactRepo.getUserWithFriendByIds([accountId])
        if (users.length > 0) {
          this.userWithFriend = users[0]
        }
      } catch (err) {
        Logger.info('ChatKitUI', err)
      }
    }
  }

  build() {
    NavDestination() {
      Column() {
        NavigationBackBuilder({
          title: $r('app.string.chat_setting'),
          backgroundColor: '#ffEFF1F4',
          leftButtonAction: () => {
            this.pathStack.pop()
          }
        })

        Row() {
          Row() {
            Column() {
              CommonAvatar({
                item: new AvatarItem(this.userWithFriend?.user?.avatar,
                  this.userWithFriend?.getAvatarName(),
                  AvatarColorUntil.getBackgroundColorById(this.userWithFriend?.user?.accountId ?? "")),
                roundRadius: 21,
                textSize: 16
              })
                .width(42)
                .height(42)

              Text(this.userWithFriend?.showName())
                .width(42)
                .height(14)
                .fontSize(12)
                .maxLines(1)
                .textOverflow({
                  overflow: TextOverflow.Ellipsis
                })
                .margin({
                  top: 6
                })
            }
            .width(42)
            .height(80)

            if (IMKitConfigCenter.enableTeam && !this.fromBotSubSession) {
              Image($r('app.media.team_invite'))
                .width(42)
                .height(42)
                .margin({
                  left: 16
                })
                .onClick(() => {
                  this.onAddButtonClick()
                })
            }
          }
          .alignSelf(ItemAlign.Start)
          .alignItems(VerticalAlign.Top)
          .height(80)
          .width('100%')
        }
        .borderRadius(8)
        .backgroundColor(Color.White)
        .margin({
          left: 20,
          right: 20,
          bottom: 12
        })
        .padding({
          left: 20,
          right: 20,
          top: 12
        })

        List() {
          ForEach(this.getFirstItems(), (item: ViewItemArrow) => {
            ListItem() {
              ViewItemBuilder(item)
            }
            .width('100%')
            .height(item.itemHeight)
            .backgroundColor(item.backgroundColor ?? Color.White)
            .onClick(() => {
              this.pathStack.pushPath({
                name: item.routerUrl,
                param: this.viewModel?.conversationId
              })
            })
          })

          ForEach(this.secondItems, (item: ViewItemSwitch) => {
            ListItem() {
              ViewItemBuilder(item)
            }
            .width('100%')
            .height(item.itemHeight)
            .backgroundColor(item.backgroundColor ?? Color.White)
          })
        }
        .borderRadius(8)
        .backgroundColor(Color.White)
        .margin({ left: 20, right: 20, top: 0 })
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor('#ffEFF1F4')
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
      this.requestData()
    })
  }
}

// 跳转页面入口函数
@Builder
export function UserSettingPageBuilder() {
  UserSettingPage()
}
