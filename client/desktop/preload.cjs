const { contextBridge, ipcRenderer } = require("electron");
contextBridge.exposeInMainWorld("radar", {
  installed: process.argv.includes("--rovin-installed"),
  pair: (action) => ipcRenderer.invoke("pair", action),
  hosts: (action, data) => ipcRenderer.invoke("hosts", action, data),
  request: (route, data) => ipcRenderer.invoke("request", route, data),
  send: (payload) => ipcRenderer.invoke("send", payload),
  open: (href) => ipcRenderer.invoke("open", href),
  copy: (text) => ipcRenderer.invoke("copy", text),
  markdown: (text) => ipcRenderer.invoke("markdown", text),
  update: (action, data) => ipcRenderer.invoke("update", action, data),
  win: (action) => ipcRenderer.invoke("win", action),
  setLocale: (locale) => ipcRenderer.invoke("locale", locale),
});
