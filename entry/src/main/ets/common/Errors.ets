import { Globals } from './Globals';

function syn(r: Resource, fallback: string): string {
  const ctx = Globals.context;
  if (ctx === undefined) {
    return fallback;
  }
  try {
    return ctx.resourceManager.getStringSync(r.id);
  } catch (e) {
    return fallback;
  }
}

function mappedResource(code: string): Resource {
  if (code === 'NOT_PAIRED' || code === 'PAIRING_REJECTED') {
    return $r('app.string.error_rejected');
  }
  if (code === 'HOST_OFFLINE') {
    return $r('app.string.error_host_offline');
  }
  if (code === 'SERVER_UNREACHABLE') {
    return $r('app.string.error_server_unreachable');
  }
  if (code === 'TRANSPORT_CLOSED' || code === 'link/offline' || code === 'CLIENT_CLOSED') {
    return $r('app.string.error_offline');
  }
  if (code === 'update-required' || code === 'bot/not-found') {
    return $r('app.string.status_update_required');
  }
  return $r('app.string.error_generic');
}

export function errorText(code: string, message: string, _lang: string): string {
  if (code === 'NOT_PAIRED' || code === 'PAIRING_REJECTED' ||
    code === 'HOST_OFFLINE' || code === 'SERVER_UNREACHABLE' ||
    code === 'TRANSPORT_CLOSED' || code === 'link/offline' || code === 'CLIENT_CLOSED' ||
    code === 'update-required' || code === 'bot/not-found') {
    return syn(mappedResource(code), message);
  }
  if (message.length > 0) {
    return message;
  }
  return syn($r('app.string.error_generic'), message);
}
