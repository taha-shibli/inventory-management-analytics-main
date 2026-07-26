-- 1. CREATE THE DIMENSION TABLE FIRST
CREATE TABLE Stock ( 
	sku_id VARCHAR(10),
    current_stock_qty DECIMAL(12, 2) NOT NULL,
    units_kg VARCHAR(10) DEFAULT 'Kg',
    avg_lead_time_days INT NOT NULL,
    max_lead_time_days INT NOT NULL,
    unit_price DECIMAL(10,2) NOT NULL,
    Primary Key(sku_id)
	);
-- 2. CREATE THE FACT TABLE SECOND
CREATE TABLE Past_Orders ( 
	order_date VARCHAR(20) NOT NULL,
    sku_id VARCHAR(10) NOT NULL,
    order_qty DECIMAL(10, 2) NOT NULL,
    FOREIGN KEY(sku_id) REFERENCES Stock(sku_id)
);

CREATE TABLE Calendar ( 
	calendar_date DATE NOT NULL
);

SELECT DATE_FORMAT(calendar_date, '%d-%m-%Y') AS calendar_date
FROM Calendar;

SELECT DATE_FORMAT(order_date, '%d-%m-%Y') AS order_date
FROM Past_Orders;


-- SET SQL_SAFE_UPDATES = 0;

-- UPDATE past_orders
-- SET order_date_clean = STR_TO_DATE(order_date, '%d-%m-%Y');

-- SELECT COUNT(*) FROM past_orders WHERE order_date_clean IS NULL;

-- ALTER TABLE past_orders DROP COLUMN order_date;
-- ALTER TABLE past_orders CHANGE order_date_clean order_date DATE;

-- SET SQL_SAFE_UPDATES = 1;