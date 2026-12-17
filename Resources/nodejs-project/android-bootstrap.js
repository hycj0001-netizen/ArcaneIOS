'use strict';
const Module = require('module');
const load = Module._load;
let installed = false;
Module._load = function(request, parent, isMain) {
  const value = load.call(this, request, parent, isMain);
  if (!installed && request === './bt/server.js') {
    installed = true;
    require('./android-playback.js');
  }
  return value;
};
