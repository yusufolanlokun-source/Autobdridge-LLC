Deploy this site on Netlify with the root of this folder as the project base.

Environment variables to add in Netlify:
- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`

How it works:
- Netlify runs `build-netlify.sh`
- That script copies `autobridge_website.html` to `index.html`
- It copies `autobridge_portal_supabase.html` to `portal/index.html`
- It also generates `portal/app-config.js` from `app-config.template.js`

Important:
- The Supabase `anon` key is safe for frontend use, but it is not secret once the browser loads the app.
- Never put your Supabase `service_role` key in Netlify frontend env vars or in any HTML/JS shipped to users.

Recommended Netlify setup:
- Build command: `bash ./build-netlify.sh`
- Publish directory: `.`

Published URLs:
- Landing page: `/`
- Client portal: `/portal/`

Deploy steps:
1. Push this folder to GitHub.
2. In Netlify, create a new site from that GitHub repo.
3. Set the build command to `bash ./build-netlify.sh`.
4. Set the publish directory to `.`
5. Add `SUPABASE_URL` and `SUPABASE_ANON_KEY` under Site configuration -> Environment variables.
6. Deploy the site.
