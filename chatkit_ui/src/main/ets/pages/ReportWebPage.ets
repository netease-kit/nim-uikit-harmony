import { ReportWebParams } from '@nimkit/common';
/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { webview } from '@kit.ArkWeb';

@ComponentV2
export struct ReportWebPage {
  webController: webview.WebviewController = new webview.WebviewController();
  @Local isLoading: boolean = true
  @Local webParams: ReportWebParams | null = null

  aboutToAppear(): void {
  }

  build() {
    NavDestination() {
      if (this.webParams !== null && this.webParams.src &&
        this.webParams.src.length > 0) {
        Stack() {
          Web({
            src: this.webParams.src,
            controller: this.webController
          })
            .onRefreshAccessedHistory(() => {
              this.isLoading = false
            })

          if (this.isLoading) {
            LoadingProgress()
              .color("#DEDEDE")
              .width(60)
              .height(60)
          }
        }
      }

    }
    .title(this.webParams?.title ?? '')
    .backgroundColor(Color.White)
    .onReady((context: NavDestinationContext) => {
      let paramsStr: string = JSON.stringify(context.pathStack.getParamByName('ReportWebPage')[0])
      this.webParams = JSON.parse(paramsStr)
    })
  }
}


@Builder
export function ReportWebPageBuilder() {
  ReportWebPage()
}