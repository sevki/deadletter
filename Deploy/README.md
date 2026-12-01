<p align="center"><img src="https://raw.githubusercontent.com/sevki/deadletter/main/Assets/deadletter.png" alt="deadletter: a ghost rising out of an airmail envelope" width="360"></p>

# deadletter (prebuilt)

This branch holds a prebuilt [deadletter](https://github.com/sevki/deadletter) worker, ready to deploy as-is: `build/worker/worker.mjs` and `build/worker/WorkerKit.wasm`, compiled from Swift by CI on `main`, plus its `wrangler.jsonc`. CI replaces this branch on every push to `main` once the tests pass, so don't edit it by hand.

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/sevki/deadletter/tree/deploy)

The deploy flow creates the R2 bucket and the Durable Objects and asks for `ADMIN_TOKEN`. The worker is stripped of debug symbols and is about 2.8 MB gzipped, so it fits the Workers Free plan's 3 MB limit.

After deploying:

1. Open `https://<your worker>/admin`, sign in with your `ADMIN_TOKEN`, add your domain, and create an account.
2. In the Cloudflare dashboard, enable **Email Routing** for the domain and add a **catch-all** rule that sends to this worker.
3. Point a JMAP client at `https://<your worker>/.well-known/jmap`.

The source, the docs and the app are on [`main`](https://github.com/sevki/deadletter).
