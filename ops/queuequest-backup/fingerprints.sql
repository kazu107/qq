SET LOCAL TIME ZONE 'UTC';
SELECT format(
  'SELECT %L, count(*), md5(coalesce(string_agg(md5(to_jsonb(t)::text), '','' ORDER BY md5(to_jsonb(t)::text)), '''')) FROM %I.%I AS t;',
  schemaname || '.' || tablename, schemaname, tablename)
FROM pg_tables
WHERE schemaname = 'public' AND left(tablename, 3) = 'qq_'
ORDER BY tablename
\gexec
