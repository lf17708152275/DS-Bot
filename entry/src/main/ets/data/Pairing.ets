import { deviceIdFor } from '../link/Keys';

export class PairingOffer {
  server: string = '';
  hostDeviceId: string = '';
  hostKey: string = '';
  code: string = '';
  name: string = '';
}

export class PairingError extends Error {
  readonly code: string;

  constructor(code: string, message: string = '') {
    super(message);
    this.code = code;
  }
}

const PAIRING_PREFIX: string = 'dsbot://pair';
const MAX_NAME: number = 64;

function isWsServer(server: string): boolean {
  return server.startsWith('wss://') || server.startsWith('ws://');
}

function decode(value: string): string {
  try {
    return decodeURIComponent(value.replaceAll('+', '%20'));
  } catch (error) {
    return value;
  }
}

// Parse/validate dsbot://pair?v=1&server=…&host=…&key=…&code=…&name=…
export function parsePairingUri(uri: string): PairingOffer {
  const trimmed = uri.trim();
  if (!trimmed.startsWith(PAIRING_PREFIX)) {
    throw new PairingError('NOT_DSBOT_PAIR');
  }
  const rest = trimmed.substring(PAIRING_PREFIX.length);
  if (!rest.startsWith('?')) {
    throw new PairingError('NOT_DSBOT_PAIR');
  }
  const query = rest.substring(1);
  const fields: Map<string, string> = new Map<string, string>();
  const parts = query.split('&');
  for (let i = 0; i < parts.length; i += 1) {
    const part = parts[i];
    const eq = part.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const key = decode(part.substring(0, eq));
    const value = decode(part.substring(eq + 1));
    fields.set(key, value);
  }
  const require = (name: string): string => {
    const value = fields.get(name);
    if (value === undefined || value.length === 0) {
      throw new PairingError('MISSING_FIELD');
    }
    return value;
  };
  if (fields.get('v') !== '1') {
    throw new PairingError('NOT_DSBOT_PAIR');
  }
  const offer = new PairingOffer();
  offer.server = require('server');
  if (!isWsServer(offer.server)) {
    throw new PairingError('INVALID_SERVER');
  }
  offer.hostDeviceId = require('host');
  offer.hostKey = require('key');
  offer.code = require('code');
  const name = fields.get('name') ?? '';
  offer.name = name.length > MAX_NAME ? name.substring(0, MAX_NAME) : name;
  if (deviceIdFor(offer.hostKey) !== offer.hostDeviceId) {
    throw new PairingError('HOST_MISMATCH');
  }
  return offer;
}

export function defaultRelayEndpoint(): string {
  return 'wss://relay.dsbot.app/v1/link';
}