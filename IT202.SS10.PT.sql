-- [Bài tập] TỐI ƯU HÓA KHO DƯỢC PHẨM

-- PHẦN 1: TẠO BẢNG Pharmacy_Inventory

DROP TABLE IF EXISTS Pharmacy_Inventory;

CREATE TABLE Pharmacy_Inventory (
    Inventory_ID  INT AUTO_INCREMENT PRIMARY KEY,
    Drug_Name     VARCHAR(255),
    Batch_Number  VARCHAR(50),
    Expiry_Date   DATE,
    Quantity      INT
);

-- PHẦN 2: CHÈN DỮ LIỆU GIẢ LẬP (2 TRIỆU DÒNG)

DELIMITER //
CREATE PROCEDURE SeedPharmacy()
BEGIN
    DECLARE i INT DEFAULT 1;
    WHILE i <= 2000000 DO
        INSERT INTO Pharmacy_Inventory (Drug_Name, Batch_Number, Expiry_Date, Quantity)
        VALUES (
            CONCAT('Drug_', FLOOR(RAND() * 10000)),
            CONCAT('BATCH', FLOOR(RAND() * 100000)),
            DATE_ADD('2020-01-01', INTERVAL FLOOR(RAND() * 2000) DAY),
            FLOOR(RAND() * 500) + 1
        );
        SET i = i + 1;
    END WHILE;
END //
DELIMITER ;

CALL SeedPharmacy();

-- PHẦN 3: SO SÁNH HIỆU NĂNG - TRƯỚC KHI CÓ INDEX

SET profiling = 1;

-- Truy vấn theo Drug_Name + Expiry_Date khi chưa có index
SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name = 'Drug_1234'
  AND Expiry_Date < '2023-01-01';

EXPLAIN SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name = 'Drug_1234'
  AND Expiry_Date < '2023-01-01';
-- Kết quả: type = ALL (full table scan)

SHOW PROFILES;

-- PHẦN 4: TRIỂN KHAI VÀ SO SÁNH CÁC LOẠI INDEX

-- Cách 1: 2 Index đơn độc lập
CREATE INDEX idx_drug_name   ON Pharmacy_Inventory(Drug_Name);
CREATE INDEX idx_expiry_date ON Pharmacy_Inventory(Expiry_Date);

SET profiling = 1;

SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name = 'Drug_1234'
  AND Expiry_Date < '2023-01-01';

EXPLAIN SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name = 'Drug_1234'
  AND Expiry_Date < '2023-01-01';
-- MySQL chỉ dùng được 1 trong 2 index đơn tại một thời điểm

SHOW PROFILES;

-- Xóa 2 index đơn trước khi tạo Composite Index
DROP INDEX idx_drug_name   ON Pharmacy_Inventory;
DROP INDEX idx_expiry_date ON Pharmacy_Inventory;

-- Cách 2: 1 Composite Index trên cả 2 cột
CREATE INDEX idx_drug_expiry ON Pharmacy_Inventory(Drug_Name, Expiry_Date);

SET profiling = 1;

SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name = 'Drug_1234'
  AND Expiry_Date < '2023-01-01';

EXPLAIN SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name = 'Drug_1234'
  AND Expiry_Date < '2023-01-01';
-- Kết quả: type = range, key = idx_drug_expiry (tối ưu nhất)

SHOW PROFILES;

-- PHẦN 5: PHÂN TÍCH HIỆN TƯỢNG INDEX BỊ "VÔ HIỆU HÓA" VỚI LIKE

-- Trường hợp 1: LIKE 'keyword%' -> VẪN dùng được Index (prefix match)
EXPLAIN SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name LIKE 'Drug_12%';
-- type = range, key = idx_drug_expiry -> Index hoạt động

-- Trường hợp 2: LIKE '%keyword%' -> Index BỊ VÔ HIỆU HÓA (full scan)
EXPLAIN SELECT * FROM Pharmacy_Inventory
WHERE Drug_Name LIKE '%Drug_12%';
-- type = ALL, key = NULL -> Index bị bỏ qua hoàn toàn

-- PHẦN 6: GIẢI PHÁP KHẮC PHỤC TÌM KIẾM CHUỖI

-- Giải pháp: Dùng FULLTEXT INDEX thay cho LIKE '%keyword%'
ALTER TABLE Pharmacy_Inventory
    ADD FULLTEXT INDEX ft_drug_name (Drug_Name);

-- Truy vấn với FULLTEXT (nhanh, không bị vô hiệu hóa)
SELECT * FROM Pharmacy_Inventory
WHERE MATCH(Drug_Name) AGAINST('Drug_12' IN BOOLEAN MODE);

EXPLAIN SELECT * FROM Pharmacy_Inventory
WHERE MATCH(Drug_Name) AGAINST('Drug_12' IN BOOLEAN MODE);
-- type = fulltext -> sử dụng Fulltext Index

-- PHẦN 7: TỔNG HỢP BÁO CÁO - NHẬN XÉT KỸ THUẬT

/*
  KẾT QUẢ SO SÁNH INDEX:
  +------------------------------+--------+-------------------+----------+
  | Tình huống                   | Type   | Key sử dụng       | Tốc độ   |
  +------------------------------+--------+-------------------+----------+
  | Không có Index               | ALL    | NULL              | ~3-5s    |
  | 2 Index đơn                  | ref    | 1 trong 2 index   | ~0.5s    |
  | Composite Index (Drug+Expiry)| range  | idx_drug_expiry   | <0.05s   |
  | LIKE '%keyword%' + Index     | ALL    | NULL (vô hiệu)    | ~3-5s    |
  | FULLTEXT + MATCH AGAINST     |fulltext| ft_drug_name      | <0.1s    |
  +------------------------------+--------+-------------------+----------+

  NHẬN XÉT:
  1. Composite Index vượt trội hơn 2 Index đơn khi truy vấn đồng thời
     nhiều