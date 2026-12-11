/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { ImageItemView } from './ImageItemView';
import { ImagesIndexModel } from './model/ImagesIndexModel';

/*
  图片查看器
 */
@CustomDialog
export struct ImageViewDialog {
  controller?: CustomDialogController
  imagesIndexModel?: ImagesIndexModel;
  // 弹窗关闭回调，用于通知父组件弹窗已关闭
  onDialogClose?: () => void;

  build() {
    ImageViewerContent({
      model: this.imagesIndexModel,
      onClose: () => {
        this.onDialogClose?.()
        this.controller?.close()
      }
    })
  }
}

/*
  查看器内容用 V2 组件承载：ImagesIndexModel 是 @ObservedV2 + @Trace imageUrls，
  预览页把缩略图后台替换成本地原图后，这里能跟着重渲染；V1 的 @BuilderParam 观察不到这个变化，
  会出现"缩略图替换成功但界面还是糊图"的问题。
 */
@ComponentV2
struct ImageViewerContent {
  @Param model?: ImagesIndexModel = undefined;
  @Param onClose?: () => void = undefined;
  private swipeController: SwiperController = new SwiperController();

  build() {
    Swiper(this.swipeController) {
      ForEach(this.model?.imageUrls ?? [], (item: string, index: number) => {
        ImageItemView({
          imageUri: item,
          thumbPixelMap: this.model?.thumbPixelMaps?.[index],
          thumbUri: this.model?.thumbUris?.[index] ?? '',
          // 当前页与左右邻页提前解码：滑过去直接是原图，不用再走一遍缩略图→原图
          isActive: index === this.model?.currentIndex,
          isNearActive: Math.abs(index - (this.model?.currentIndex ?? 0)) <= 1
        })
          .width('100%')
          .height('100%')
        // key 只用下标：缩略图换成本地原图时复用同一个 item，避免整页重建导致闪一下
      }, (item: string, index: number) => `${index}`)
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .autoPlay(false)
    .loop(false)
    .indicator(false)
    .effectMode(EdgeEffect.Fade)
    .index(this.model?.currentIndex)
    .cachedCount(3)
    .onChange((index: number) => {
      if (this.model !== undefined) {
        this.model.currentIndex = index
      }
    })
    .onClick(() => {
      this.onClose?.()
    })
  }
}
