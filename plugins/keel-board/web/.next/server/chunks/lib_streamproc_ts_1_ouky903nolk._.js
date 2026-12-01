module.exports=[53510,e=>{"use strict";var t=e.i(74533),o=e.i(89171);e.s(["f",0,function(e){let n=new TextEncoder,r=new ReadableStream({start(o){let r=!1,a=e=>{r||o.enqueue(n.encode(JSON.stringify(e)+"\n"))},s=e=>{r||(a({type:"exit",code:e}),r=!0,o.close())};e.banner&&a({type:"stdout",data:e.banner});let d=(0,t.spawn)(e.command,e.args,{cwd:e.cwd,env:process.env,stdio:["ignore","pipe","pipe"]}),i=e.timeoutMs?setTimeout(()=>{a({type:"stderr",data:`
[keel-board] timed out after ${e.timeoutMs}ms — killing.
`}),d.kill("SIGKILL")},e.timeoutMs):null;d.stdout.on("data",e=>a({type:"stdout",data:e.toString()})),d.stderr.on("data",e=>a({type:"stderr",data:e.toString()})),d.on("error",e=>{i&&clearTimeout(i),a({type:"stderr",data:`
[keel-board] could not start: ${e.message}
`}),s(-1)}),d.on("close",e=>{i&&clearTimeout(i),s(e??-1)})}});return new o.NextResponse(r,{headers:{"Content-Type":"application/x-ndjson; charset=utf-8","Cache-Control":"no-store, no-transform"}})}])}];

//# sourceMappingURL=lib_streamproc_ts_1_ouky903nolk._.js.map