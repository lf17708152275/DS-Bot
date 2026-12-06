import linkCryptoTest from './LinkCrypto.test';
import cryptoKatTest from './CryptoKAT.test';
import algorithmProbeTest from './AlgorithmProbe.test';
import parityTest from './Parity.test';

export default function testsuite() {
  linkCryptoTest();
  cryptoKatTest();
  algorithmProbeTest();
  parityTest();
}
