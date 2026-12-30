-- 双库双账号最小权限：每个账号只能操作自己的库
CREATE DATABASE IF NOT EXISTS site1db;
CREATE DATABASE IF NOT EXISTS site2db;

CREATE USER 'site1_user'@'localhost' IDENTIFIED BY '<your-password>';
CREATE USER 'site2_user'@'localhost' IDENTIFIED BY '<your-password>';

GRANT ALL PRIVILEGES ON site1db.* TO 'site1_user'@'localhost';
GRANT ALL PRIVILEGES ON site2db.* TO 'site2_user'@'localhost';

FLUSH PRIVILEGES;

-- 验证：site1_user 访问 site2db 应被拒绝（ERROR 1044）
-- SHOW GRANTS FOR 'site1_user'@'localhost';
