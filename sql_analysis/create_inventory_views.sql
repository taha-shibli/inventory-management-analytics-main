-- ====================================================================
-- SECTION 1: THE FOUNDATION VIEWS (Replaces the Master CTE Block)
-- ====================================================================

-- 1. Base Revenue
CREATE OR REPLACE VIEW inventory_management.vw_base_revenue AS 
SELECT s.sku_id, coalesce(ROUND(SUM(p.order_qty * s.unit_price),2),0) as total_revenue
FROM inventory_management.stock s
LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id AND p.order_date between '2019-06-13' AND '2020-06-13'
GROUP BY 1;

CREATE OR REPLACE VIEW inventory_management.vw_weekly_revenue AS 
SELECT p.order_date, coalesce(ROUND(SUM(p.order_qty * s.unit_price),2),0) as weekly_revenue
FROM inventory_management.stock s
LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id AND p.order_date between '2019-06-13' AND '2020-06-13'
GROUP BY 1;

-- 2. ABC Classification (Includes the math CTE inside it)
CREATE OR REPLACE VIEW inventory_management.vw_abc_classification AS 
WITH global_abc_math AS (
    SELECT sku_id, total_revenue, 
           SUM(total_revenue) OVER (ORDER BY total_revenue desc) as cum_sum, 
           (SUM(total_revenue) OVER (ORDER BY total_revenue desc)/SUM(total_revenue) OVER ())*100 AS cum_sum_percent
    FROM inventory_management.vw_base_revenue
)
SELECT sku_id, total_revenue, cum_sum_percent,
CASE
	WHEN cum_sum_percent<=70 then 'A [High-Value]'
	WHEN cum_sum_percent<=90 then 'B [Medium Value]'
	ELSE 'C [Less Value]' 
END AS `ABC_Category`
FROM global_abc_math;

-- 3. Weekly Volume
CREATE OR REPLACE VIEW inventory_management.vw_weekly_volume AS 
SELECT sku_id, extract(Week from order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
FROM inventory_management.past_orders
WHERE order_date between '2019-06-13' AND '2020-06-13'
GROUP BY 1,2;

-- 4. Coefficient of Variation
CREATE OR REPLACE VIEW inventory_management.vw_coef_of_var AS 
SELECT sku_id, AVG(SUM_order_qty) as avg_order_qty, 
       stddev_samp(SUM_order_qty) as stddev_order_qty, 
       stddev_samp(SUM_order_qty)/AVG(SUM_order_qty) as final_coef_of_var,
       ROUND(PERCENT_RANK() OVER (ORDER BY stddev_samp(SUM_order_qty)/AVG(SUM_order_qty)),2) AS cv_percentile
FROM inventory_management.vw_weekly_volume
GROUP BY 1;

-- 5. XYZ Classification
CREATE OR REPLACE VIEW inventory_management.vw_xyz_classification AS 
SELECT sku_id, ROUND(final_coef_of_var, 2) AS final_coef_of_var, 
CASE
    WHEN final_coef_of_var IS NULL THEN 'Z[Uncertain_Demand]' 
	WHEN cv_percentile <= 0.2 then 'X[Uniform_Demand]'
	WHEN cv_percentile <= 0.5 then 'Y[Variable_Demand]'
	ELSE 'Z[Uncertain_Demand]'
END AS `XYZ_classification`
FROM inventory_management.vw_coef_of_var;

-- 6. Safety Stock
CREATE OR REPLACE VIEW inventory_management.vw_safety_stock AS 
SELECT c.sku_id, c.avg_order_qty, s.avg_lead_time_days, 
       ROUND(1.65 * c.stddev_order_qty * sqrt(s.avg_lead_time_days/7),2) as safety_stock_level
FROM inventory_management.vw_coef_of_var c
JOIN inventory_management.stock s ON c.sku_id = s.sku_id;

-- 7. Reorder Point
CREATE OR REPLACE VIEW inventory_management.vw_reorder_point AS 
SELECT sku_id, safety_stock_level, 
       ROUND((avg_order_qty * (avg_lead_time_days/7)) + safety_stock_level,2) as reorder_point
FROM inventory_management.vw_safety_stock;

-- 8. Current Health
CREATE OR REPLACE VIEW inventory_management.vw_current_health AS 
SELECT r.sku_id, s.current_stock_qty, s.avg_lead_time_days, r.safety_stock_level, r.reorder_point,
CASE
    WHEN s.current_stock_qty = 0 THEN 'CRITICAL: Out of Stock'
    WHEN s.current_stock_qty <=  r.safety_stock_level THEN 'DANGER: Below Safety Stock'
    WHEN s.current_stock_qty <=  r.reorder_point THEN 'ACTION: Place Order (Below ROP)'
    ELSE 'Healthy: Sufficient Stock'
END AS current_stk_health
FROM inventory_management.vw_reorder_point r
JOIN inventory_management.stock s ON r.sku_id = s.sku_id;

-- 9. Annual Revenue
CREATE OR REPLACE VIEW inventory_management.vw_sku_annual_revenue AS 
SELECT p.sku_id, SUM(p.order_qty * s.unit_price) as sku_total_Revenue
FROM inventory_management.past_orders p
JOIN inventory_management.stock s ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1;

-- 10. Dead Stock
CREATE OR REPLACE VIEW inventory_management.vw_dead_stock AS 
SELECT s.sku_id, s.current_stock_qty, ROUND(s.current_stock_qty * s.unit_price,2) as dead_stock_price 
FROM inventory_management.stock s 
LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id 
WHERE p.sku_id IS NULL;

-- 11. Over Stock
CREATE OR REPLACE VIEW inventory_management.vw_over_stock AS 
SELECT p.sku_id, ROUND((MAX(current_stock_qty)/SUM(p.order_qty))*12,2) as months_of_cover, 
       ROUND(MAX(current_stock_qty)*MAX(s.unit_price),2) as capital_tied_up
FROM inventory_management.past_orders p
JOIN inventory_management.stock s ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1;


-- ====================================================================
-- SECTION 2: THE REPORT VIEWS (Your Terminal Queries for Power BI)
-- ====================================================================

-- Report 3: Risk Matrix (AX, BY, CZ, etc.)
CREATE OR REPLACE VIEW inventory_management.vw_rpt_risk_matrix AS
SELECT 
    abc.ABC_Category, 
    xyz.XYZ_classification,
    abc.sku_id, 
    abc.total_revenue,
    xyz.final_coef_of_var
FROM inventory_management.vw_abc_classification abc
JOIN inventory_management.vw_xyz_classification xyz ON abc.sku_id = xyz.sku_id;

-- Report 6: Efficiency & Turnover
CREATE OR REPLACE VIEW inventory_management.vw_rpt_efficiency AS
SELECT p.sku_id, ROUND(SUM(p.order_qty)/NULLIF(MAX(s.current_stock_qty),0),2) as itr, 
       ROUND((MAX(s.current_stock_qty)/NULLIF(SUM(p.order_qty),0))*365,2) as days_of_cover
FROM inventory_management.past_orders p
JOIN inventory_management.stock s ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1;

-- Report 7: Revenue at Risk 
CREATE OR REPLACE VIEW inventory_management.vw_rpt_revenue_at_risk AS
SELECT c.current_stk_health, 
       ROUND(SUM(sar.sku_total_Revenue) / NULLIF((SELECT SUM(sku_total_Revenue) FROM inventory_management.vw_sku_annual_revenue),0)*100.0,2) as health_percent
FROM inventory_management.vw_current_health c
JOIN inventory_management.vw_sku_annual_revenue sar ON c.sku_id = sar.sku_id
WHERE c.current_stk_health IN ('CRITICAL: Out of Stock', 'DANGER: Below Safety Stock')
GROUP BY 1;

-- Report 9: Lead Time Risk Predictor
CREATE OR REPLACE VIEW inventory_management.vw_rpt_lead_time_risk AS
SELECT current_stk_health, ROUND(AVG(avg_lead_time_days),2) as avg_lead_time_days, COUNT(current_stk_health) as count_current_stk_health
FROM inventory_management.vw_current_health
GROUP BY 1;

-- Report 10: Operational Policy Recommendations
CREATE OR REPLACE VIEW inventory_management.vw_rpt_operational_policy AS
SELECT
    CASE 
         WHEN abc.ABC_Category='A [High-Value]' AND xyz.XYZ_classification = 'X[Uniform_Demand]' THEN 'Tight Control: Lean / Just-In-Time'
         WHEN abc.ABC_Category='A [High-Value]' AND xyz.XYZ_classification = 'Y[Variable_Demand]' THEN 'Tight Control: Regular Review / Seasonal Forecast'
         WHEN abc.ABC_Category='A [High-Value]' AND xyz.XYZ_classification = 'Z[Uncertain_Demand]' THEN 'High Risk: Aggressive Buffer / Close Supplier Tracking'
         WHEN abc.ABC_Category='B [Medium Value]' AND xyz.XYZ_classification = 'X[Uniform_Demand]' THEN 'Standard Managed: Automated Reorder (Fixed ROP)'
         WHEN abc.ABC_Category='B [Medium Value]' AND xyz.XYZ_classification = 'Y[Variable_Demand]' THEN 'Standard Managed: Periodic Review'
         WHEN abc.ABC_Category='B [Medium Value]' AND xyz.XYZ_classification = 'Z[Uncertain_Demand]' THEN 'Standard Managed: Medium Safety Stock Cushion'
         WHEN abc.ABC_Category='C [Less Value]' AND xyz.XYZ_classification = 'X[Uniform_Demand]' THEN 'Low Priority: Automated Bulk Reorder'
         WHEN abc.ABC_Category='C [Less Value]' AND xyz.XYZ_classification = 'Y[Variable_Demand]' THEN 'Low Priority: Infrequent Review'
         WHEN abc.ABC_Category='C [Less Value]' AND xyz.XYZ_classification = 'Z[Uncertain_Demand]' THEN 'Low Priority: Run Lean / Consider Order-on-Demand'
    END as operational_policy_recommendation,
    abc.ABC_Category, 
    xyz.XYZ_classification,
    abc.sku_id, 
    abc.total_revenue,
    xyz.final_coef_of_var
FROM inventory_management.vw_abc_classification abc
JOIN inventory_management.vw_xyz_classification xyz ON abc.sku_id = xyz.sku_id;

CREATE OR REPLACE VIEW inventory_management.vw_value_warehouse AS 
SELECT s.sku_id, coalesce(ROUND(SUM(s.current_stock_qty * s.unit_price),2),0) as current_value_in_wh
FROM inventory_management.stock s
GROUP BY 1;

CREATE OR REPLACE VIEW inventory_management.vw_weekly_demand_sheet AS 
SELECT s.sku_id, coalesce(ROUND(SUM(s.current_stock_qty * s.unit_price),2),0) as current_value_in_wh
FROM inventory_management.stock s
GROUP BY 1;