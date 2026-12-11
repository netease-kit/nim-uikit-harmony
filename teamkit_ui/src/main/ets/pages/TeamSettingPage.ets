/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { TextEditParams } from './TextEditPage'
import { Logger , RouteNames } from '@nimkit/common';
import {
  AvatarColorUntil,
  AvatarItem,
  CommonAvatar,
  CommonConfirmDialog,
  NavigationBackBuilder,
  NECommonUtils
} from '@nimkit/common'
import {
  V2NIMError,
  V2NIMTeamChatBannedMode,
  V2NIMTeamInviteMode,
  V2NIMTeamMemberRole,
  V2NIMTeamType
} from '@nimsdk/base'
import { TeamMemberWithUser } from '@nimkit/chatkit'
import { TeamSettingViewModel } from '../viewModel/TeamViewModel'
import {
  ChatKitClient,
  ConversationRepo,
  IMKitConfigCenter,
  LocalConversationRepo,
  NEAIUserCache,
  NEUserWithFriend,
  PersonSelectParam,
  TeamRepo,
  TeamSettingParam
} from '@nimkit/chatkit'
import { MemberListParams } from './TeamMemberListPage'
import { TeamInfoPageParam } from './TeamInfoPage'

@ComponentV2
export struct TeamSettingPage {
  pathStack: NavPathStack = new NavPathStack()
  teamId: string = ''
  // @Local team?:V2NIMTeam
  //
  // @Local teamMemberList:V2NIMTeamMember[] = []

  @Local teamViewModel?: TeamSettingViewModel

  dialogLeaveGroupTeamDialogController: CustomDialogController = new CustomDialogController({
    builder: CommonConfirmDialog({
      title: $r('app.string.team_group_left'),
      confirmContent: $r('app.string.team_group_left_content'),
      confirm: () => {
        this.leftGroupTeam()
      },
    }),
  })
  dialogDismissTeamController: CustomDialogController = new CustomDialogController({
    builder: CommonConfirmDialog({
      title: $r('app.string.team_dismiss'),
      confirmContent: $r('app.string.team_dismiss_content'),
      confirm: () => {
        this.dismissTeam()
      },
    }),
  })
  dialogLeaveTeamController: CustomDialogController = new CustomDialogController({
    builder: CommonConfirmDialog({
      title: $r('app.string.team_left'),
      confirmContent: $r('app.string.team_left_content'),
      confirm: () => {
        this.leftTeam()
      },
    }),
  })

  build() {
    NavDestination() {
      NavigationBackBuilder({
        title: $r('app.string.team_setting'),
        backgroundColor: '#ffEFF1F4',
        leftButtonAction: () => {
          this.pathStack.pop()
        }
      })
      if (this.teamViewModel?.team) {
        Column() {
          Column() {
            Row() {
              if (this.teamViewModel.displayAvatar) {
                Image(this.teamViewModel.displayAvatar)
                  .width(42)
                  .height(42)
                  .draggable(false)
                  .objectFit(ImageFit.Cover)
                  .syncLoad(false)
                  .borderRadius(18)
                  .margin({
                    right: 12
                  })
              } else {
                Stack() {
                  Text(this.teamViewModel.team.name)
                    .fontSize(14)
                    .fontColor('#ffFFFFFF')
                    .ellipsisMode(EllipsisMode.END)
                    .textAlign(TextAlign.Center)
                    .margin({
                      left: 6,
                      right: 6
                    })
                    .width('100%')
                    .maxLines(1)
                }
                .width(42)
                .height(42)
                .backgroundColor(AvatarColorUntil.getBackgroundColorById(this.teamViewModel.team.teamId))
                .borderRadius(18)
                .margin({
                  right: 12
                })
              }

              Column() {
                Text(this.teamViewModel.team.name)
                  .fontColor('#ff333333')
                  .fontSize(16)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .maxLines(1)
                  .ellipsisMode(EllipsisMode.END)
                  .width('100%')

                Row() {
                  Text($r('app.string.team_id'))
                    .fontColor('#ff999999')
                    .fontSize(12)
                  Text(this.teamViewModel.team.teamId)
                    .fontColor('#ff999999')
                    .fontSize(12)
                }
                .margin({ top: 4 })
                .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .width('70%')
              .margin({
                right: 12
              })

              Blank().layoutWeight(1)

              Button({
                type: ButtonType.Capsule
              }) {
                Image($r('app.media.arrow_right'))
                  .width(4.92)
                  .height(9.54)
              }
              .backgroundColor(Color.Transparent)
              .width(16)
              .height(16)
              .onClick(() => {
                const teamInfo = this.teamViewModel?.team
                if (!teamInfo) {
                  return
                }
                const param: TeamInfoPageParam = {
                  teamInfo: teamInfo,
                  teamAvatar: this.teamViewModel?.displayAvatar ?? '',
                  onTeamAvatarChanged: (avatar: string) => {
                    this.teamViewModel?.applyLocalTeamAvatar(avatar)
                  }
                }
                this.pathStack.pushPath({
                  name: RouteNames.TEAM_INFO_PAGE,
                  param: param,
                  onPop: (popInfo: PopInfo) => {
                    const updatedAvatar = popInfo.result as string | undefined
                    if (updatedAvatar) {
                      this.teamViewModel?.applyLocalTeamAvatar(updatedAvatar)
                    }
                  }
                })
              })

            }.margin({
              bottom: 12, right: 16
            })

            Divider()
              .color('#ffF5F8FC').height(1)

            Row() {
              Text(this.isGroupTeam() ? $r('app.string.team_group_member') :
              $r('app.string.team_member'))
                .fontSize(16)
                .fontColor('#ff333333')

              Blank().layoutWeight(1)

              Text(this.teamViewModel.team.memberCount + '')
                .fontColor('#ff999999')
                .fontSize(16).margin({
                right: 8
              })

              Image($r('app.media.arrow_right'))
                .width(4.92)
                .height(9.54)
            }.margin({
              top: 12,
              bottom: 12
            }).onClick(() => {
              let params: MemberListParams = {
                caseRole: !this.isGroupTeam(),
                teamId: this.teamId
              }
              this.pathStack.pushPath({
                name: RouteNames.TEAM_MEMBER_LIST_PAGE,
                param: params
              })
            })

            List({
              space: 15
            }) {
              if (this.haveAddTeamMemberPermission()) {
                ListItem() {
                  Image($r('app.media.team_invite'))
                    .width(32)
                    .height(32)
                    .onClick(() => {
                      //goto invite new team member
                      this.gotoAddNewMember()
                    })
                }
              }

              ForEach(this.teamViewModel.teamMemberList, (teamMember: TeamMemberWithUser) => {
                ListItem() {
                  CommonAvatar({
                    item: new AvatarItem(teamMember.getAvatar(),
                      teamMember.getAvatarName().slice(teamMember.getAvatarName().length > 2 ?
                        teamMember.getAvatarName().length - 2 : 0),
                      AvatarColorUntil.getBackgroundColorById(teamMember.getAccId()))
                  }).width(32)
                    .height(32)
                    .onClick(() => {
                      this.openMemberInfo(teamMember.teamMember.accountId)
                    })
                }
              })
            }
            .scrollBar(BarState.Off)
            .width('100%')
            .height(32)
            .listDirection(Axis.Horizontal)
          }
          .width('100%')
          .padding({
            left: 16,
            right: 16,
            top: 16,
            bottom: 16
          })
          .margin({
            bottom: 12
          })
          .alignItems(HorizontalAlign.Start)
          .borderRadius(8)
          .backgroundColor('#ffffffff')


          Column() {
            if (IMKitConfigCenter.enablePin) {
              Row() {
                Text($r('app.string.setting_pin'))
                  .fontSize(16)
                  .fontColor('#ff333333')

                Blank().layoutWeight(1)

                Image($r('app.media.arrow_right'))
                  .width(4.92)
                  .height(9.54)
              }
              .height(40)
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                const conversationId = ChatKitClient.nim.conversationIdUtil.teamConversationId(this.teamViewModel?.teamId)
                this.pathStack.pushPath({
                  name: RouteNames.PIN_MESSAGE_PAGE,
                  param: conversationId,
                })
              })
            }

            // @deprecated 老的历史记录逻辑
            // Row() {
            //   Text($r('app.string.team_history_record'))
            //     .fontSize(16)
            //     .fontColor('#ff333333')
            //
            //   Blank().layoutWeight(1)
            //
            //   Image($r('app.media.arrow_right'))
            //     .width(4.92)
            //     .height(9.54)
            // }
            // .height(40)
            // .width('100%')
            // .alignItems(VerticalAlign.Center)
            // .onClick(() => {
            //   this.pathStack.pushPath({
            //     name: RouteNames.TEAM_HISTORY_PAGE,
            //     param: this.teamViewModel?.teamId,
            //   })
            // })

            Row() {
              Text($r('app.string.search_chat_history'))
                .fontSize(16)
                .fontColor('#ff333333')

              Blank().layoutWeight(1)

              Image($r('app.media.arrow_right'))
                .width(4.92)
                .height(9.54)
            }
            .height(40)
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.pathStack.pushPath({
                name: RouteNames.SEARCH_FTS_HISTORY_PAGE,
                param: ChatKitClient.nim.conversationIdUtil.teamConversationId(this.teamViewModel?.teamId),
              })
            })

            Row() {
              Text($r("app.string.setting_message_notify"))
                .fontSize(16)
                .fontColor('#ff333333')

              Blank().layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.teamViewModel?.isMessageNotify })
                .selectedColor("#337EFF")
                .width(46)
                .height(28)
                .onClick(() => {
                  let isOn = this.teamViewModel?.isMessageNotify ?? false
                  this.teamViewModel?.setTeamNotify(!isOn)
                })
            }
            .height(40)
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Divider()
              .color('#ffF5F8FC').height(1)

            Row() {
              Text($r("app.string.setting_message_stick_top"))
                .fontSize(16)
                .fontColor('#ff333333')

              Blank().layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.teamViewModel?.isStickTop })
                .selectedColor("#337EFF")
                .width(46)
                .height(28)
                .onClick(() => {
                  let isOn = this.teamViewModel?.isStickTop ?? false
                  this.teamViewModel?.stickTopConversation(!isOn)
                })
            }
            .height(40)
            .width('100%')
            .alignItems(VerticalAlign.Center)


            if (!this.isGroupTeam()) {
              Divider()
                .color('#ffF5F8FC').height(1)

              Row() {
                Text($r('app.string.team_nick'))
                  .fontSize(16)
                  .fontColor('#ff333333')

                Blank().layoutWeight(1)

                Image($r('app.media.arrow_right'))
                  .width(4.92)
                  .height(9.54)
              }
              .height(40)
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                const params: TextEditParams = {
                  content: this.teamViewModel?.mineTeamMember?.teamNick ?? '',
                  title: $r('app.string.team_nick'),
                  maxLength: 30,
                  showSave: true
                }
                this.pathStack.pushPath({
                  name: RouteNames.TEXT_EDIT_PAGE,
                  param: params,
                  onPop: (popInfo: PopInfo) => {
                    let teamNick = popInfo.result as string | undefined
                    if (teamNick !== undefined) {
                      this.teamViewModel?.updateTeamNick(teamNick)
                    }
                  }
                })
              })
            }
          }
          .width('100%')
          .padding({
            left: 16,
            right: 16
          })
          .margin({
            bottom: 12
          })
          .alignItems(HorizontalAlign.Start)
          .borderRadius(8)
          .backgroundColor('#ffffffff')

          if (
            !this.isGroupTeam() && (
              this.teamViewModel?.mineTeamMember?.memberRole === V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_OWNER ||
                this.teamViewModel?.mineTeamMember?.memberRole === V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_MANAGER
            )
          ) {
            Column() {

              if (this.teamViewModel?.mineTeamMember?.memberRole === V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_OWNER) {
                Row() {
                  Text($r('app.string.team_mute'))
                    .fontSize(16)
                    .fontColor('#ff333333')

                  Blank().layoutWeight(1)

                  Toggle({
                    type: ToggleType.Switch,
                    isOn: this.teamViewModel?.team.chatBannedMode ===
                    V2NIMTeamChatBannedMode.V2NIM_TEAM_CHAT_BANNED_MODE_BANNED_NORMAL
                  })
                    .selectedColor("#337EFF")
                    .width(46)
                    .height(28)
                    .onClick(() => {
                      let isOn: boolean = this.teamViewModel?.team?.chatBannedMode ===
                      V2NIMTeamChatBannedMode.V2NIM_TEAM_CHAT_BANNED_MODE_BANNED_NORMAL
                      this.teamViewModel?.bannedTeam(!isOn)
                    })
                }
                .height(40)
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Divider()
                  .color('#ffF5F8FC').height(1)
              }

              Row() {
                Text($r('app.string.team_manage'))
                  .fontSize(16)
                  .fontColor('#ff333333')

                Blank().layoutWeight(1)

                Image($r('app.media.arrow_right'))
                  .width(4.92)
                  .height(9.54)
              }
              .height(40)
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                // goto  team manage page
                this.pathStack.pushPath({
                  name: RouteNames.TEAM_MANAGE_PAGE,
                  param: this.teamViewModel?.team
                })
              })

            }
            .width('100%')
            .padding({
              left: 16,
              right: 16
            })
            .margin({
              bottom: 12
            })
            .alignItems(HorizontalAlign.Start)
            .borderRadius(8)
            .backgroundColor('#ffffffff')
          }

          if (this.isGroupTeam()) {
            Button($r('app.string.team_group_left'), { type: ButtonType.Normal, stateEffect: true })
              .borderRadius(8)
              .backgroundColor(Color.White)
              .fontColor('#ffE6605C')
              .fontSize(16)
              .width('100%')
              .height(40)
              .onClick(() => {
                this.showLeaveGroupTeamDialog()
              })
          } else {
            Button(
              this.teamViewModel?.mineTeamMember?.memberRole === V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_OWNER ?
              $r('app.string.team_dismiss') :
              $r('app.string.team_left'),
              { type: ButtonType.Normal, stateEffect: true })
              .borderRadius(8)
              .backgroundColor(Color.White)
              .fontColor('#ffE6605C')
              .fontSize(16)
              .width('100%')
              .height(40)
              .onClick(() => {
                if (this.teamViewModel?.mineTeamMember?.memberRole ===
                V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_OWNER) {
                  this.showDismissTeamDialog()
                } else {
                  this.showLeaveTeamDialog()
                }
              })
          }


        }
        .width('100%')
        .height('100%')
        .padding({
          left: 20,
          right: 20,
          top: 18,
          bottom: 18

        })
        .backgroundColor('#ffEFF1F4')
      }

    }
    .hideTitleBar(true)
    .backgroundColor('#ffEFF1F4')
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
      this.requestTeamInfo()
    })
  }

  private async isAIUser(accountId: string): Promise<boolean> {
    if (!IMKitConfigCenter.enableAI) {
      return false
    }
    if (NEAIUserCache.getAIUser(accountId)) {
      return true
    }
    try {
      await NEAIUserCache.getInstance().load()
    } catch (err) {
      Logger.error('TeamKit', err)
    }
    return NEAIUserCache.getAIUser(accountId) !== undefined
  }

  private async openMemberInfo(accountId?: string): Promise<void> {
    if (!accountId) {
      return
    }
    if (accountId === ChatKitClient.getLoginUserId()) {
      this.pathStack.pushPath({
        name: RouteNames.MINE_INFO_PAGE
      })
      return
    }
    if (await this.isAIUser(accountId)) {
      this.pathStack.pushPath({ name: RouteNames.AI_PERSON_INFO_PAGE, param: accountId })
      return
    }
    this.pathStack.pushPath({ name: RouteNames.PERSON_INFO_PAGE, param: accountId })
  }

  aboutToDisappear(): void {
    this.dialogLeaveTeamController.close()
    this.dialogLeaveGroupTeamDialogController.close()
    this.dialogDismissTeamController.close()
    this.teamViewModel?.destroy()
  }

  //弹框退出讨论组
  showLeaveGroupTeamDialog() {
    this.dialogLeaveGroupTeamDialogController.open()
  }

  //退出讨论组
  async leftGroupTeam() {
    ChatKitClient.selfLeaveTeam = true
    try {
      // 如果只剩一个非数字人成员，讨论组退出时直接解散，避免把群主转让给数字人。
      if (this.isLastNonAIGroupMember()) {
        this.dismissTeam()
        return
      }
      // 如果是群主，先转让群，否则直接退出
      if (this.teamViewModel?.mineTeamMember?.memberRole ===
      V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_OWNER) {
        const nextOwnerId = this.teamViewModel?.teamMemberList.find(member =>
        member.teamMember.accountId !== ChatKitClient.getLoginUserId() &&
          !NEAIUserCache.getAIUser(member.teamMember.accountId))?.getAccId()
        if (!nextOwnerId) {
          this.dismissTeam()
          return
        }
        await TeamRepo.transferTeamOwner(
          this.teamId,
          V2NIMTeamType.V2NIM_TEAM_TYPE_NORMAL,
          nextOwnerId,
          true
        )
        this.backToConversationList(false)
      } else {
        this.leftTeam()
      }
    } catch (e) {

    }
  }

  private isLastNonAIGroupMember(): boolean {
    const teamMemberList = this.teamViewModel?.teamMemberList
    if (!teamMemberList || teamMemberList.length <= 0) {
      return this.teamViewModel?.team?.memberCount !== undefined &&
        this.teamViewModel.team.memberCount <= 1
    }
    return teamMemberList.filter(member => !NEAIUserCache.getAIUser(member.teamMember.accountId)).length <= 1
  }

  //弹框解散群组
  showDismissTeamDialog() {
    this.dialogDismissTeamController.open()
  }

  //解散群组
  async dismissTeam() {
    ChatKitClient.selfLeaveTeam = true
    // 退群/解散群之前，先取消会话置顶
    try {
      const conversationId = ChatKitClient.nim.conversationIdUtil.teamConversationId(this.teamId)
      if (IMKitConfigCenter.enableLocalConversation) {
        await LocalConversationRepo.stickTopConversation(conversationId, false)
      } else {
        await ConversationRepo.stickTopConversation(conversationId, false)
      }
    } catch (e) {
      // 取消置顶失败不影响退群操作
      ChatKitClient.logger?.debug('dismissTeam: unStickTop failed', e)
    }
    TeamRepo.dismissTeam(this.teamId, V2NIMTeamType.V2NIM_TEAM_TYPE_NORMAL).then(() => {
      const pathNames = this.pathStack.getAllPathName()
      if (pathNames.includes('MyTeamsPage')) {
        this.pathStack.popToName('MyTeamsPage')
      } else {
        this.backToConversationList(false)
      }
    }).catch((err: Error) => {
      // 解散失败要回滚全局标志，否则「被移出群」的强制退出弹窗会被永久吞掉
      ChatKitClient.selfLeaveTeam = false
      NECommonUtils.showToast($r('app.string.team_dismiss_failed'))
      ChatKitClient.logger?.error(`dismissTeam failed: ${err.message}`)
    })
  }

  /**
   * 退群/解散/转让群主后回到会话列表。
   * 不能盲目按固定层数 pop：栈顶与聊天根页之间可能还夹着群成员、群公告等页面，
   * 层数不匹配时聊天根页会残留在栈里，它的返回回调不执行，右侧就恢复不出空态占位页。
   * 这里统一先回到聊天根页，再把它弹出，由聊天根页的 onPop 恢复占位页。
   */
  private backToConversationList(animated: boolean): void {
    const pathNames = this.pathStack.getAllPathName()
    if (pathNames.includes('ChatP2PPage') || pathNames.includes('ChatTeamPage') ||
      pathNames.includes('ChatBotSubSessionPage')) {
      // 与 10.9.60 一致：退群/解散后直接回到会话列表。
      // 不能只退到聊天根页再弹一层——聊天页下面可能还压着群名片页、搜索群组页等入口页，
      // 那样会退到这些已经失去意义的页面。清空详情栈后由壳层恢复右栏占位页。
      this.pathStack.clear(animated)
      this.getUIContext().getHostContext()?.eventHub.emit('teamExitResetDetail')
      return
    }
    this.pathStack.pop(animated)
  }

  //弹框退出群组
  showLeaveTeamDialog() {
    this.dialogLeaveTeamController.open()
  }

  //退出群组
  async leftTeam() {
    ChatKitClient.selfLeaveTeam = true
    // 退群之前，先取消会话置顶
    try {
      const conversationId = ChatKitClient.nim.conversationIdUtil.teamConversationId(this.teamId)
      if (IMKitConfigCenter.enableLocalConversation) {
        await LocalConversationRepo.stickTopConversation(conversationId, false)
      } else {
        await ConversationRepo.stickTopConversation(conversationId, false)
      }
    } catch (e) {
      // 取消置顶失败不影响退群操作
      ChatKitClient.logger?.debug('leftTeam: unStickTop failed', e)
    }
    TeamRepo.leaveTeam(this.teamId, V2NIMTeamType.V2NIM_TEAM_TYPE_NORMAL).then(() => {
      const pathNames = this.pathStack.getAllPathName()
      if (pathNames.includes('MyTeamsPage')) {
        this.pathStack.popToName('MyTeamsPage')
      } else {
        this.backToConversationList(false)
      }
    }).catch((err: Error) => {
      // 退群失败同样回滚，否则后续被动退群提醒不再弹出
      ChatKitClient.selfLeaveTeam = false
      NECommonUtils.showToast($r('app.string.team_leave_failed'))
      ChatKitClient.logger?.error(`leftTeam failed: ${err.message}`)
    })
  }

  //是否有添加成员的权限
  haveAddTeamMemberPermission(): boolean {
    if (this.teamViewModel?.team) {
      if (TeamRepo.isGroupTeam(this.teamViewModel?.team)) {
        return true
      }
      if (this.teamViewModel?.team.inviteMode == V2NIMTeamInviteMode.V2NIM_TEAM_INVITE_MODE_ALL) {
        return true
      } else if (
        this.teamViewModel?.mineTeamMember?.memberRole === V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_OWNER ||
          this.teamViewModel?.mineTeamMember?.memberRole === V2NIMTeamMemberRole.V2NIM_TEAM_MEMBER_ROLE_MANAGER
      ) {
        return true
      }
    }
    return false

  }

  //是否是讨论组
  isGroupTeam(): boolean {
    if (this.teamViewModel?.team) {
      return TeamRepo.isGroupTeam(this.teamViewModel?.team)
    }
    return false
  }

  requestTeamInfo() {
    let index = this.pathStack.getIndexByName('TeamSettingPage')
    this.teamId = this.pathStack.getParamByIndex(index[0]) as string
    this.teamViewModel = new TeamSettingViewModel(this.teamId)
    this.teamViewModel.initTeamInfo()
  }

  // 邀请人入群选择返回
  teamSelectorCallback = async (selectedList: NEUserWithFriend[]) => {
    try {
      this.pathStack.pop()
      if (!this.haveAddTeamMemberPermission()) {
        NECommonUtils.showToast($r('app.string.team_operate_no_permission_tip'))
        return
      }
      let invitees = selectedList.map(user => user.user?.accountId ?? '')
      TeamRepo.inviteMember(this.teamId,
        V2NIMTeamType.V2NIM_TEAM_TYPE_NORMAL,
        invitees
      ).then((accIds) => {
        ChatKitClient.logger?.debug(`inviteMember success ${accIds.join(',')}`)
      })
        .catch((e: V2NIMError) => {
          ChatKitClient.logger?.debug(`inviteMember faile ${e.message}`)
          NECommonUtils.showToast($r('app.string.common_operate_failed'))
        })
    } catch (err) {
      ChatKitClient.logger?.debug(err)
    }
  }

  //添加新成员
  gotoAddNewMember() {
    this.pathStack.pushPath({
      name: RouteNames.PERSON_SELECT_PAGE,
      param: new PersonSelectParam(this.teamSelectorCallback,
        this.teamViewModel?.teamMemberList.map(member => member.getAccId()),
        this.getMemberInviteCountLimit(),
        true
      )
    })
  }

  //获取群邀请人数限制
  getMemberInviteCountLimit(): number {
    if (this.teamViewModel?.team) {
      return this.teamViewModel?.team?.memberLimit - this.teamViewModel?.team?.memberCount
    }
    return 200
  }
}

// 跳转页面入口函数
@Builder
export function TeamSettingPageBuilder() {
  TeamSettingPage()
}
