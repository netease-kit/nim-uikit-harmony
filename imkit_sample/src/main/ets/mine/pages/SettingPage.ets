import { FeatureFlags } from '@nimkit/common';
/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import {
  CommonConstants,
  DoubleAlertDialog,
  NavigationBackBuilder,
  NECommonUtils,
  RouteNames,
  ViewItemBuilder,
  ViewItemSwitch
} from '@nimkit/common';
import { ChatKitClient, ConversationRepo, IMKitConfigCenter, LocalConversationRepo } from '@nimkit/chatkit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { resolveLocalConversationEnabled } from '../../manager/GlobalConfigStorage';

// 跳转页面入口函数
@Builder
function SettingPageBuilder() {
  SettingPage()
}

@ComponentV2
export struct SettingPage {
  pathStack: NavPathStack = new NavPathStack()
  @Local localConversationOrOpen: boolean = true
  dataPreferences: preferences.Preferences | undefined
  @Local secondItems: ViewItemSwitch[] = []
  private context = getContext(this) as common.UIAbilityContext;
  logoutDialog?: CustomDialogController = new CustomDialogController({
    builder: DoubleAlertDialog({
      title: $r('app.string.mine_setting_logout'),
      message: $r('app.string.mine_setting_logout_confirm'),
      sureText: $r('app.string.mine_setting_logout_yes'),
      cancelText: $r('app.string.mine_setting_logout_no'),
      sureAction: this.logout
    }),
    cornerRadius: 14,
    backgroundColor: Color.White,
    height: 140,
    width: 270,
  })

  aboutToAppear(): void {
    let options: preferences.Options = { name: 'imkit_data' };
    this.dataPreferences = preferences.getPreferencesSync(getContext(this), options);
    this.localConversationOrOpen = resolveLocalConversationEnabled(
      this.dataPreferences?.getSync(CommonConstants.KEY_SETTING_LOCAL_CONVERSATION, undefined) as boolean | undefined
    )

    this.secondItems = [
      // 听筒模式开关（暂时隐藏，通过长按语音消息切换）
      // {
      //   title: $r('app.string.mine_setting_earpiece'),
      //   itemHeight: 48,
      //   isOpen: this.earpieceOpen,
      //   switchChange: this.earpieceModeSwitchChange
      // },
      {
        title: $r('app.string.mine_setting_conversation'),
        itemHeight: 48,
        isOpen: this.localConversationOrOpen,
        switchChange: ((isOpen: boolean) => {
          this.saveConversationModeAndRestart(isOpen)
        })
      },
    ]
  }

  private saveConversationModeAndRestart(isOpen: boolean): void {
    if (!this.dataPreferences) {
      return
    }
    this.dataPreferences.putSync(CommonConstants.KEY_SETTING_LOCAL_CONVERSATION, isOpen)
    this.dataPreferences.flush((err: BusinessError) => {
      if (err) {
        console.error("Failed to flush. code =" + err.code + ", message =" + err.message);
        return;
      }
      console.info("Succeeded in flushing.");
      IMKitConfigCenter.enableLocalConversation = isOpen
      this.exitApp()
    })
  }

  private exitApp(): void {
    let applicationContext = this.context.getApplicationContext();
    try {
      applicationContext.killAllProcesses();
    } catch (error) {
      console.error(`exitApp fail, error: ${JSON.stringify(error)}`);
    }
  }

  async logout() {
    try {
      await ChatKitClient.nim.loginService.logout()
      ConversationRepo.removeAllConversationListener()
      LocalConversationRepo.removeAllConversationListener()
      // 先清当前会话通知出口，再销毁，避免 @ 提醒缓存与本地会话 SDK 停在旧值
      ChatKitClient.setCurrentConversationId('')
      ChatKitClient.onDestroy()
    } catch (err) {
      console.error(err)
      NECommonUtils.showToast(err)
    }
  }

  aboutToDisappear(): void {
    this.logoutDialog = undefined
  }

  build() {
    NavDestination() {
      Column() {
        NavigationBackBuilder({
          title: $r('app.string.mine_setting'),
          backgroundColor: '#EFF1F4',
          leftButtonAction: () => {
            this.pathStack.pop()
          }
        })

        Column({ space: 12 }) {
          // 第一组：子页面导航入口
          List() {
            ListItem() {
              ViewItemBuilder({
                title: $r('app.string.mine_setting_notify_title'),
                itemHeight: 48,
                routerUrl: 'NotifySettingPage',
                rightIcon: $r('app.media.arrow_right')
              })
            }
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .onClick(() => {
              this.pathStack.pushPath({ name: RouteNames.NOTIFY_SETTING_PAGE })
            })

            ListItem() {
              ViewItemBuilder({
                title: $r('app.string.mine_setting_global_config'),
                itemHeight: 48,
                routerUrl: 'GlobalConfigPage',
                rightIcon: $r('app.media.arrow_right')
              })
            }
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .onClick(() => {
              this.pathStack.pushPath({ name: RouteNames.GLOBAL_CONFIG_PAGE })
            })

            ListItem() {
              ViewItemBuilder({
                title: $r('app.string.push_config'),
                itemHeight: 48,
                routerUrl: 'PushConfigPage',
                rightIcon: $r('app.media.arrow_right')
              })
            }
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .onClick(() => {
              this.pathStack.pushPath({ name: RouteNames.PUSH_CONFIG_PAGE })
            })

            if (FeatureFlags.translate) {
              ListItem() {
                ViewItemBuilder({
                  title: $r('app.string.mine_setting_translation'),
                  itemHeight: 48,
                  routerUrl: 'TranslationSettingPage',
                  rightIcon: $r('app.media.arrow_right')
                })
              }
              .width('100%')
              .height(48)
              .backgroundColor(Color.White)
              .onClick(() => {
                this.pathStack.pushPath({ name: RouteNames.TRANSLATION_SETTING_PAGE })
              })
            }

            ListItem() {
              ViewItemBuilder({
                title: $r('app.string.translation_app_language'),
                itemHeight: 48,
                routerUrl: 'AppLanguagePage',
                rightIcon: $r('app.media.arrow_right')
              })
            }
            .width('100%')
            .height(48)
            .backgroundColor(Color.White)
            .onClick(() => {
              this.pathStack.pushPath({ name: RouteNames.APP_LANGUAGE_PAGE })
            })
          }
          .borderRadius(8)
          .backgroundColor(Color.White)
          .margin({ left: 20, right: 20, top: 0 })

          // 第二组：当页基础开关
          List() {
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

          // 退出登录
          Row() {
            Text($r('app.string.mine_setting_logout'))
              .fontColor("#E6605C")
              .textAlign(TextAlign.Center)
              .width('100%')
          }
          .alignItems(VerticalAlign.Center)
          .height(48)
          .onClick(() => {
            this.logoutDialog?.open()
          })
          .borderRadius(8)
          .backgroundColor(Color.White)
          .margin({ left: 20, right: 20, top: 0 })
        }
      }
    }
    .hideTitleBar(true)
    .backgroundColor('#EFF1F4')
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
    })
  }
}
