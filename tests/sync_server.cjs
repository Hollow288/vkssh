const [, , dir, entry] = process.argv;
const {start} = require(entry);
const {randomBytes} = require('node:crypto');
const token = randomBytes(32).toString('hex');
const secondToken = randomBytes(32).toString('hex');
const server = start({port:0,dir,users:{demo:token,other:secondToken}});
server.on('listening',()=>console.log(JSON.stringify({token,secondToken,port:server.address().port})));
process.stdin.resume();
process.stdin.on('end',()=>{ server.close();server.closeAllConnections(); });
