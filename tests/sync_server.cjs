const {start} = require('../sync/sync.cjs');
const {randomBytes} = require('node:crypto');
const token = randomBytes(32).toString('hex');
const server = start({port:0,dir:process.argv[2],users:{demo:token}});
server.on('listening',()=>console.log(JSON.stringify({token,port:server.address().port})));
process.stdin.resume();
process.stdin.on('end',()=>{ server.close();server.closeAllConnections(); });