import localUnitTest from './LocalUnit.test';
import conversationUpdateUtilsTest from './ConversationUpdateUtils.test';
import constantTest from './Constant.test';
import conversationDataTest from './ConversationData.test';
import conversationGroupModelTest from './ConversationGroupModel.test';
import conversationOpenIntentTest from './ConversationOpenIntent.test';

import conversationViewModelRefillTest from './ConversationViewModelRefill.test';

export default function testsuite() {
  conversationViewModelRefillTest();
  localUnitTest(); conversationUpdateUtilsTest(); constantTest(); conversationDataTest(); conversationGroupModelTest();
  conversationOpenIntentTest();
}
