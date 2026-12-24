# spacesicily.com

Source of Andrea Cravana's portfolio website. The live site is https://spacesicily.com.

- `docs/`: the website, plain HTML with no build step. Open `docs/index.html` to preview it.
- `deploy/`: scripts that set up a Proxmox container to serve it through a Cloudflare Tunnel.

The server checks this repository every five minutes, so a push to `main` updates the site.

All rights reserved, except the B612 font in `docs/fonts`, which has its own license there.
