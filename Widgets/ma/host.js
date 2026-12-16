// Inside Ukishima window.host stores the data; in a plain browser localStorage stands in.
const store = window.host ? window.host.storage : {
  get: async k => { try { return JSON.parse(localStorage.getItem(k)); } catch { return null; } },
  set: async (k, v) => { localStorage.setItem(k, JSON.stringify(v)); }
};
