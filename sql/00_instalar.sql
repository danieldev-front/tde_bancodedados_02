-- =====================================================================
-- 00_instalar.sql  |  recria o banco do zero, na ordem correta.
-- deve ser executado na pasta de repositorios
--   mysql -u root -p --default-character-set=utf8mb4 < sql/00_instalar.sql
-- =====================================================================
SOURCE sql/01_esquema.sql;
SOURCE sql/02_carga_dados.sql;
SOURCE sql/03_views.sql;
SOURCE sql/04_rotinas.sql;
SOURCE sql/05_triggers.sql;
SOURCE sql/06_seguranca.sql;
