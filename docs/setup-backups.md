# Database backups

Supabase's free plan keeps no backups. This makes a full copy every Sunday and
keeps each one for 90 days. Every run also loads its copy into a throwaway
database, and fails if that does not work. Set up since 14 December 2026.

The copy holds everybody's data, so it goes in a **private** repository. Lekha's
own repository is public, and so is anything its workflows save. The backup
refuses to run in a public one.

1. On GitHub, make a new repository called `lekha-backups`. Choose **Private**.
2. Add a file called `.github/workflows/backup.yml` and paste in everything from
   [`tools/db-backup/backup.yml`](../tools/db-backup/backup.yml).
3. In Supabase, press **Connect** at the top, then **Direct**, then **Session
   pooler**, and copy the connection string. It starts with `postgresql://`. Put
   your database password in place of `[YOUR-DATABASE-PASSWORD]`, brackets
   included. Letters and numbers only: an @ in it breaks the address. (Forgotten
   it? **Reset database password** is on the same page. Nothing in Lekha uses
   that password, so resetting it breaks nothing but this backup.)
4. In `lekha-backups`: **Settings → Secrets and variables → Actions → New
   repository secret**. Name it `DATABASE_URL` and paste the address.
5. **Actions → Back up Lekha → Run workflow**. When it goes green there is a file
   under **Artifacts** at the bottom of the run.

## Putting one back

Each run proves that its copy loads into a plain database. Loading one into a new
Supabase project, which is what a real loss would need, has not been tried. With
the new project's own Session pooler address:

```
pg_restore --no-owner --data-only --dbname "postgresql://..." lekha.dump
```

Run [`supabase/setup.sql`](../supabase/setup.sql) there first. It makes the tables;
the copy fills them.

GitHub turns scheduled workflows off after 60 days without a commit in the
repository, and emails first. Open Actions and turn it back on if that happens.
