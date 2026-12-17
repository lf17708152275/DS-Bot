import linkCryptoTest from './LinkCrypto.test';
import cryptoKatTest from './CryptoKAT.test';
import algorithmProbeTest from './AlgorithmProbe.test';
import parityTest from './Parity.test';
import linkParityTest from './LinkParity.test';
import us1ParityTest from './US1Parity.test';
import us2ParityTest from './US2Parity.test';
import us3ParityTest from './US3Parity.test';
import cloudAuthParityTest from './CloudAuthParity.test';
import sidebarOrderParityTest from './SidebarOrderParity.test';
import us9ParityTest from './US9Parity.test';
import followupParityTest from './FollowupParity.test';
import deepViewParityTest from './DeepViewParity.test';

export default function testsuite() {
  linkCryptoTest();
  cryptoKatTest();
  algorithmProbeTest();
  parityTest();
  linkParityTest();
  us1ParityTest();
  us2ParityTest();
  us3ParityTest();
  cloudAuthParityTest();
  sidebarOrderParityTest();
  us9ParityTest();
  followupParityTest();
  deepViewParityTest();
}
