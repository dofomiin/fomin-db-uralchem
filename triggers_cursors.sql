
USE uralchem_db;

CREATE TABLE IF NOT EXISTS site_waste_counts (
    site_id INT PRIMARY KEY,
    records_count INT NOT NULL DEFAULT 0,
    FOREIGN KEY (site_id) REFERENCES production_sites(site_id)
);

INSERT INTO site_waste_counts (site_id, records_count)
SELECT ps.site_id, COUNT(wr.waste_record_id)
FROM production_sites ps
LEFT JOIN waste_records wr ON ps.site_id = wr.site_id
GROUP BY ps.site_id
ON DUPLICATE KEY UPDATE records_count = VALUES(records_count);

CREATE TABLE IF NOT EXISTS production_sites_backup (
    site_id INT PRIMARY KEY,
    site_code VARCHAR(10),
    site_name VARCHAR(100),
    object_type VARCHAR(50),
    region VARCHAR(100),
    iso14001 BOOLEAN,
    backup_date DATETIME
);

CREATE TABLE IF NOT EXISTS waste_alerts (
    alert_id INT AUTO_INCREMENT PRIMARY KEY,
    waste_record_id INT NOT NULL,
    site_id INT NOT NULL,
    report_year INT NOT NULL,
    generated_volume DECIMAL(15,2) NOT NULL,
    alert_level VARCHAR(20) NOT NULL,
    created_at DATETIME NOT NULL
);

DELIMITER %%

DROP TRIGGER IF EXISTS trg_waste_insert%%

CREATE TRIGGER trg_waste_insert
AFTER INSERT ON waste_records
FOR EACH ROW
UPDATE site_waste_counts
SET records_count = records_count + 1
WHERE site_id = NEW.site_id%%

DROP TRIGGER IF EXISTS trg_waste_delete%%

CREATE TRIGGER trg_waste_delete
AFTER DELETE ON waste_records
FOR EACH ROW
UPDATE site_waste_counts
SET records_count = records_count - 1
WHERE site_id = OLD.site_id%%

DROP TRIGGER IF EXISTS trg_waste_update%%

CREATE TRIGGER trg_waste_update
AFTER UPDATE ON waste_records
FOR EACH ROW
BEGIN
    IF OLD.site_id <> NEW.site_id THEN
        UPDATE site_waste_counts
        SET records_count = records_count - 1
        WHERE site_id = OLD.site_id;

        UPDATE site_waste_counts
        SET records_count = records_count + 1
        WHERE site_id = NEW.site_id;
    END IF;
END%%

DROP PROCEDURE IF EXISTS backup_production_sites%%

CREATE PROCEDURE backup_production_sites()
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_site_id INT;
    DECLARE v_site_code VARCHAR(10);
    DECLARE v_site_name VARCHAR(100);
    DECLARE v_object_type VARCHAR(50);
    DECLARE v_region VARCHAR(100);
    DECLARE v_iso14001 BOOLEAN;

    DECLARE cur_sites CURSOR FOR
        SELECT site_id, site_code, site_name,
               object_type, region, iso14001
        FROM production_sites;

    DECLARE CONTINUE HANDLER FOR NOT FOUND
        SET v_done = 1;

    DELETE FROM production_sites_backup;

    OPEN cur_sites;

    sites_loop: LOOP
        FETCH cur_sites INTO
            v_site_id, v_site_code, v_site_name,
            v_object_type, v_region, v_iso14001;

        IF v_done = 1 THEN
            LEAVE sites_loop;
        END IF;

        INSERT INTO production_sites_backup (
            site_id, site_code, site_name,
            object_type, region, iso14001,
            backup_date
        )
        VALUES (
            v_site_id, v_site_code, v_site_name,
            v_object_type, v_region, v_iso14001,
            NOW()
        );
    END LOOP;

    CLOSE cur_sites;
END%%

DROP PROCEDURE IF EXISTS generate_waste_alerts%%

CREATE PROCEDURE generate_waste_alerts()
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_record_id INT;
    DECLARE v_site_id INT;
    DECLARE v_year INT;
    DECLARE v_volume DECIMAL(15,2);

    DECLARE cur_waste CURSOR FOR
        SELECT waste_record_id, site_id,
               report_year, generated_volume
        FROM waste_records;

    DECLARE CONTINUE HANDLER FOR NOT FOUND
        SET v_done = 1;

    DELETE FROM waste_alerts;

    OPEN cur_waste;

    waste_loop: LOOP
        FETCH cur_waste INTO
            v_record_id, v_site_id,
            v_year, v_volume;

        IF v_done = 1 THEN
            LEAVE waste_loop;
        END IF;

        IF v_volume > 400 THEN
            INSERT INTO waste_alerts (
                waste_record_id, site_id,
                report_year, generated_volume,
                alert_level, created_at
            )
            VALUES (
                v_record_id, v_site_id,
                v_year, v_volume,
                'Высокий', NOW()
            );

        ELSE INSERT INTO waste_alerts (
                waste_record_id, site_id,
                report_year, generated_volume,
                alert_level, created_at
            )
            VALUES (
                v_record_id, v_site_id,
                v_year, v_volume,
                'Средний', NOW()
            );
        END IF;
    END LOOP;

    CLOSE cur_waste;
END%%

DELIMITER ;

CALL backup_production_sites();

CALL generate_waste_alerts();

SELECT * FROM site_waste_counts;

SELECT * FROM production_sites_backup;

SELECT * FROM waste_alerts;

START TRANSACTION;

INSERT INTO waste_records
(site_id, report_year, waste_type_id,
 generated_volume, accumulated_volume, data_source)
VALUES (1, 2099, 1, 100, 0, 'Trigger test');

SELECT * FROM site_waste_counts
WHERE site_id IN (1, 2);

UPDATE waste_records
SET site_id = 2
WHERE site_id = 1
  AND report_year = 2099
  AND waste_type_id = 1;

SELECT * FROM site_waste_counts
WHERE site_id IN (1, 2);

DELETE FROM waste_records
WHERE site_id = 2
  AND report_year = 2099
  AND waste_type_id = 1;

SELECT * FROM site_waste_counts
WHERE site_id IN (1, 2);

ROLLBACK;