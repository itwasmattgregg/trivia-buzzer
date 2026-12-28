// We import the CSS which is extracted to its own file by esbuild.
// Remove this line if you add a your own CSS build pipeline (e.g postcss).
import '../css/app.css';

// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import 'phoenix_html';
// Establish Phoenix Socket and LiveView configuration.
import { Socket } from 'phoenix';
import { LiveSocket } from 'phoenix_live_view';
import topbar from '../vendor/topbar';

let csrfToken = document
  .querySelector("meta[name='csrf-token']")
  ?.getAttribute('content');

// Show progress bar on live navigation and form submits
topbar.config({
  barColors: { 0: '#00d4aa' },
  shadowColor: 'rgba(0, 0, 0, .3)',
});
window.addEventListener('phx:page-loading-start', (info) => topbar.show());
window.addEventListener('phx:page-loading-stop', (info) => topbar.hide());

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()

// Toast message system
const TOAST_ICONS = { success: '✓', info: 'ℹ', warning: '⚠', danger: '✕' };

// Screen readers only announce changes inside live regions that already exist,
// so both regions are created up front and toasts are added to them.
const createToastRegion = (role, live) => {
  const region = document.createElement('div');
  region.className = 'toast-region';
  region.setAttribute('role', role);
  region.setAttribute('aria-live', live);
  document.body.appendChild(region);
  return region;
};

const toastRegions = {
  status: createToastRegion('status', 'polite'),
  alert: createToastRegion('alert', 'assertive'),
};

const Toast = {
  show: (message, type = 'info', duration = 3000) => {
    const toastType = Object.keys(TOAST_ICONS).includes(type) ? type : 'info';

    // Remove any existing toasts
    document.querySelectorAll('.toast').forEach((toast) => toast.remove());

    // Build with textContent, never innerHTML: messages may come from the server
    const icon = document.createElement('span');
    icon.className = 'toast-icon';
    icon.setAttribute('aria-hidden', 'true');
    icon.textContent = TOAST_ICONS[toastType];

    const text = document.createElement('span');
    text.className = 'toast-message';
    text.textContent = message;

    const content = document.createElement('div');
    content.className = 'toast-content';
    content.append(icon, text);

    const toast = document.createElement('div');
    toast.className = `toast ${toastType}`;
    toast.appendChild(content);

    // Add to page
    const region = toastType === 'danger' ? 'alert' : 'status';
    toastRegions[region].appendChild(toast);

    // Trigger animation
    setTimeout(() => toast.classList.add('show'), 10);

    // Auto remove
    setTimeout(() => {
      toast.classList.remove('show');
      setTimeout(() => toast.remove(), 300);
    }, duration);
  },
};

// Toasts requested by the server: push_event(socket, "toast", %{message: ..., type: ...})
window.addEventListener('phx:toast', (e) => {
  if (e.detail && e.detail.message) {
    Toast.show(e.detail.message, e.detail.type || 'info');
  }
});

// Local Storage Management
const PLAYER_NAME_KEY = 'trivia_buzzer_player_name';
const PLAYER_TOKEN_PREFIX = 'trivia_buzzer_player_token_';
const LEGACY_PLAYER_ID_PREFIX = 'trivia_buzzer_player_id_';

// Reading window.localStorage or window.sessionStorage throws when the browser
// blocks storage. LiveView needs both to connect, so fall back to a store that
// lasts as long as the page.
const memoryStorage = () => {
  const items = new Map();
  return {
    getItem: (key) => (items.has(key) ? items.get(key) : null),
    setItem: (key, value) => items.set(key, String(value)),
    removeItem: (key) => items.delete(key),
  };
};

const browserStorage = (name) => {
  try {
    return window[name] || memoryStorage();
  } catch (_error) {
    return memoryStorage();
  }
};

const localStore = browserStorage('localStorage');
const sessionStore = browserStorage('sessionStorage');

// Individual calls can fail too, for example when the quota is zero or used up.
// Remembering the player is a convenience, so carry on without it.
const withStorage = (callback) => {
  try {
    return callback(localStore);
  } catch (_error) {
    return null;
  }
};

const PlayerStorage = {
  savePlayerName: (name) => {
    if (name && name.trim()) {
      withStorage((storage) => storage.setItem(PLAYER_NAME_KEY, name.trim()));
    }
  },

  getPlayerName: () =>
    withStorage((storage) => storage.getItem(PLAYER_NAME_KEY)) || '',

  // The token is issued by the server and proves which player this browser is
  savePlayerToken: (gameCode, token) => {
    if (gameCode && token) {
      withStorage((storage) =>
        storage.setItem(`${PLAYER_TOKEN_PREFIX}${gameCode}`, token)
      );
    }
  },

  getPlayerToken: (gameCode) =>
    withStorage((storage) =>
      storage.getItem(`${PLAYER_TOKEN_PREFIX}${gameCode}`)
    ),

  clearPlayerToken: (gameCode) => {
    withStorage((storage) =>
      storage.removeItem(`${PLAYER_TOKEN_PREFIX}${gameCode}`)
    );
  },

  // Raw player ids are no longer accepted by the server
  removeLegacyPlayerIds: () => {
    withStorage((storage) => {
      Object.keys(storage)
        .filter((key) => key.startsWith(LEGACY_PLAYER_ID_PREFIX))
        .forEach((key) => storage.removeItem(key));
    });
  },
};

PlayerStorage.removeLegacyPlayerIds();

// LiveView hooks for local storage
const Hooks = {
  // Remembers the player's name. Used on the join form.
  PlayerName: {
    mounted() {
      const input = this.el.querySelector('#player_name') || this.el;
      if (input.value === '') {
        input.value = PlayerStorage.getPlayerName();
      }

      this.handleEvent('save_player_name', ({ name }) => {
        PlayerStorage.savePlayerName(name);
      });
    },
  },

  // Restores the player's session in a game after a reload or reconnect
  PlayerGame: {
    mounted() {
      this.handleEvent('store_player_token', ({ token, game_code }) => {
        PlayerStorage.savePlayerToken(game_code, token);
      });

      this.handleEvent('clear_player_token', ({ game_code }) => {
        PlayerStorage.clearPlayerToken(game_code);
      });

      // Also handled here because the join form, and its hook, are gone from
      // the page once joining has succeeded
      this.handleEvent('save_player_name', ({ name }) => {
        PlayerStorage.savePlayerName(name);
      });

      this.restorePlayer();
    },

    reconnected() {
      this.restorePlayer();
    },

    restorePlayer() {
      const token = PlayerStorage.getPlayerToken(this.el.dataset.gameCode);
      if (token) {
        this.pushEvent('restore_player', { token });
      }
    },
  },
};

// Register hooks with LiveSocket
let liveSocket = new LiveSocket('/live', Socket, {
  params: { _csrf_token: csrfToken },
  hooks: Hooks,
  localStorage: localStore,
  sessionStorage: sessionStore,
});

// connect if there are any LiveViews on the page
liveSocket.connect();

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket;

// Copy to clipboard functionality with toast messages

// For browsers and non-secure (http) pages without the async clipboard API.
// Leaves the text of an adjacent input selected if copying is not possible, so
// that it can still be copied by hand.
const copyWithSelection = (text, button) => {
  const field = document.createElement('textarea');
  field.value = text;
  field.readOnly = true;
  field.style.position = 'fixed';
  field.style.top = '0';
  field.style.opacity = '0';
  document.body.appendChild(field);
  field.select();

  let copied = false;
  try {
    copied = document.execCommand('copy');
  } catch (_error) {
    copied = false;
  }

  field.remove();
  button.focus({ preventScroll: true });

  if (!copied) {
    const input = button.parentElement?.querySelector('input');
    if (input) input.select();
  }

  return copied;
};

const copyText = async (text, button) => {
  if (!text) return false;

  if (navigator.clipboard && navigator.clipboard.writeText) {
    try {
      await navigator.clipboard.writeText(text);
      return true;
    } catch (_error) {
      // Permission denied or page not focused: try the fallback
    }
  }

  return copyWithSelection(text, button);
};

const COPY_BUTTONS = [
  {
    selector: "[phx-click='copy_code']",
    attribute: 'data-code',
    success: 'Game code copied to clipboard!',
    failure: 'Failed to copy game code',
  },
  {
    selector: "[phx-click='copy_link']",
    attribute: 'data-link',
    success: 'Game link copied to clipboard!',
    failure: 'Failed to copy game link',
  },
];

document.addEventListener('click', (e) => {
  COPY_BUTTONS.forEach(({ selector, attribute, success, failure }) => {
    const button = e.target.closest(selector);
    if (!button) return;

    copyText(button.getAttribute(attribute), button).then((copied) => {
      Toast.show(copied ? success : failure, copied ? 'success' : 'danger');
    });
  });
});
