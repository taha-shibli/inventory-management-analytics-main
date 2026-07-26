-- ====================================================================
-- INVENTORY MANAGEMENT CAPSTONE: ANALYSIS ROADMAP & BLUPEPRINT
-- ====================================================================


-- ====================================================================
-- MASTER CTE CHAIN (Highlight this block + ONE query below to execute)
-- ====================================================================
WITH 
global_revenue_foundation AS ( 
    SELECT s.sku_id, coalesce(ROUND(SUM(p.order_qty * s.unit_price),2),0) as total_revenue
    FROM inventory_management.stock s
    LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id AND p.order_date between '2019-06-13' AND '2020-06-13'
    GROUP BY 1
),
global_abc_math AS (
    SELECT sku_id, total_revenue, 
           SUM(total_revenue) OVER (ORDER BY total_revenue desc) as cum_sum, 
           (SUM(total_revenue) OVER (ORDER BY total_revenue desc)/SUM(total_revenue) OVER ())*100 AS cum_sum_percent
    FROM global_revenue_foundation
),
global_abc_classification AS ( 
    SELECT sku_id, total_revenue, cum_sum_percent,
    CASE
        WHEN cum_sum_percent<=70 then 'Category A'
        WHEN cum_sum_percent<=90 then 'Category B'
        ELSE 'Category C' 
    END AS `ABC_Category`
    FROM global_abc_math
),
global_weekly_volume AS ( 
    SELECT sku_id, extract(Week from order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    WHERE order_date between '2019-06-13' AND '2020-06-13'
    GROUP BY 1,2
),
global_coef_of_var AS (
    SELECT sku_id, ROUND(AVG(SUM_order_qty),2) as avg_order_qty, 
           ROUND(stddev_samp(SUM_order_qty),2) as stddev_order_qty, 
          ROUND( stddev_samp(SUM_order_qty)/AVG(SUM_order_qty),2) as final_coef_of_var,
          ROUND(PERCENT_RANK() OVER (ORDER BY stddev_samp(SUM_order_qty)/AVG(SUM_order_qty)),2) AS cv_percentile
    FROM global_weekly_volume
    GROUP BY 1
),
global_xyz_classification AS (
    SELECT sku_id, ROUND(final_coef_of_var, 2) AS final_coef_of_var, 
    CASE
        WHEN final_coef_of_var IS NULL THEN 'Z[Uncertain_Demand]' -- Safety handle for single-week order spikes
        WHEN cv_percentile <= 0.2 then 'X[Uniform_Demand]'
        WHEN cv_percentile <= 0.5 then 'Y[Variable_Demand]'
        ELSE 'Z[Uncertain_Demand]'
    END AS `XYZ_classification`
    FROM global_coef_of_var
),
global_safety_stock AS ( 
    SELECT c.sku_id, c.avg_order_qty, s.avg_lead_time_days, 
           ROUND(1.65 * c.stddev_order_qty * sqrt(s.avg_lead_time_days/7),2) as safety_stock_level
    FROM global_coef_of_var c
    JOIN inventory_management.stock s ON c.sku_id = s.sku_id
),
global_reorder_point AS (
    SELECT sku_id, safety_stock_level, 
           ROUND((avg_order_qty * (avg_lead_time_days/7)) + safety_stock_level,2) as reorder_point
    FROM global_safety_stock 
),
global_current_health AS (
    SELECT r.sku_id, s.current_stock_qty, s.avg_lead_time_days, r.safety_stock_level, r.reorder_point,
    CASE
        WHEN s.current_stock_qty = 0 THEN 'CRITICAL: Out of Stock'
        WHEN s.current_stock_qty <=  r.safety_stock_level THEN 'DANGER: Below Safety Stock'
        WHEN s.current_stock_qty <=  r.reorder_point THEN 'ACTION: Place Order (Below ROP)'
        ELSE 'Healthy: Sufficient Stock'
    END AS current_stk_health
    FROM global_reorder_point r
    JOIN inventory_management.stock s ON r.sku_id = s.sku_id
),
global_sku_annual_revenue AS (
    SELECT p.sku_id, SUM(p.order_qty * s.unit_price) as sku_total_Revenue
    FROM inventory_management.past_orders p
    JOIN inventory_management.stock s ON p.sku_id = s.sku_id
    WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
    GROUP BY 1
),
global_dead_stock AS (
    SELECT s.sku_id, s.current_stock_qty, ROUND(s.current_stock_qty * s.unit_price,2) as dead_stock_price 
    FROM inventory_management.stock s 
    LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id 
    WHERE p.sku_id IS NULL
),
global_over_stock AS (
    SELECT p.sku_id, ROUND((MAX(current_stock_qty)/SUM(p.order_qty))*12,2) as months_of_cover, 
           ROUND(MAX(current_stock_qty)*MAX(s.unit_price),2) as capital_tied_up
    FROM inventory_management.past_orders p
    JOIN inventory_management.stock s ON p.sku_id = s.sku_id
    WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
    GROUP BY 1
)
-- SELECT * from inventory_management.stock LIMIT 10;
-- SELECT * from inventory_management.past_orders;
-- ====================================================================
-- THE TERMINAL QUERIES (Choose ONE to execute with the CTE block above)
-- ====================================================================

/*
-- 1. Prioritization: Which SKUs generate most of the revenue? 
--    -> (ABC classification via cumulative revenue %)
SELECT sku_id, total_revenue, cum_sum_percent, ABC_Category
FROM global_abc_classification
ORDER BY total_revenue DESC;
*/


/*
-- 2. Predictability: Which SKUs have stable vs volatile weekly demand? 
--    -> (XYZ via coefficient of variation)
-- WHAT IS THE AVERAGE WEEKLY ORDERS FOR A PARTICULAR SKU
-- FOR THAT AVERAGE WHAT IS THE STANDARD DEVIATION OF THAT PARTCOULAR SKU
-- YOU WILL HAVE TO GROUP THEM BY SKU and then see how average and standard deviation is on a weekly basis
-- all this can be done using the past_orders table as you can see it clearly
SELECT sku_id, final_coef_of_var, XYZ_classification
FROM global_xyz_classification;
*/


/*
-- 3. Combined Risk View: Cross ABC x XYZ into a 9-cell matrix. 
--    -> Note: AZ items (high value, unpredictable) need very different handling than CX items (low value, stable).
SELECT 
    abc.ABC_Category, 
    xyz.XYZ_classification,
    abc.sku_id, 
    abc.total_revenue,
    xyz.final_coef_of_var
FROM global_abc_classification abc
JOIN global_xyz_classification xyz ON abc.sku_id = xyz.sku_id
ORDER BY abc.ABC_Category ASC, xyz.XYZ_classification ASC, abc.total_revenue DESC;
*/


/*
-- 4. Stock Policy: What should safety stock and reorder point be per SKU, 
--    -> Given its demand variability and supplier lead time?
-- reorder point is = daily demand * avg_ lead time + safety stock
-- SS = Z * StandDev * SQRT(Lead_Time)
SELECT sku_id, safety_stock_level, reorder_point
FROM global_reorder_point;
*/


/*
-- 5. Current Health: Which SKUs are out of stock, below safety stock, or fine right now?
SELECT sku_id, current_stock_qty, safety_stock_level, reorder_point, current_stk_health
FROM global_current_health
ORDER BY CASE
            WHEN current_stock_qty = 0 THEN 1
            WHEN current_stock_qty <=  safety_stock_level THEN 2
            WHEN current_stock_qty <=  reorder_point THEN 3
            ELSE 4
         END ASC;
*/


/*
-- 6. Efficiency: How fast is inventory turning over, and where is it slow?
-- (Note: This question doesn't require the CTEs above, it can run independently)
select p.sku_id, ROUND(SUM(p.order_qty)/NULLIF(MAX(s.current_stock_qty),0),2) as itr, 
       ROUND((MAX(s.current_stock_qty)/NULLIF(SUM(p.order_qty),0))*365,2) as days_of_cover
FROM inventory_management.past_orders p
JOIN inventory_management.stock s ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1
ORDER BY itr desc, days_of_cover asc;
-- ITR : Higher the itr the higher the rate at which inventory gets burnt
-- daysofcover : the days for how long the stock is going to last
*/


/*
-- 7. Revenue at Risk (Not Just SKU Count):
--    -> The original dashboard says "284 SKUs need reordering." That's not that useful on its own. 
--    -> Better: What % of total annual revenue is currently sitting in out-of-stock or below-safety-stock SKUs? 
--    -> A stockout on a $5 item and a stockout on an A-class item are not equally urgent — weight the risk by revenue.

SELECT c.current_stk_health, ROUND(SUM(sar.sku_total_Revenue) / NULLIF((SELECT SUM(sku_total_Revenue) FROM global_sku_annual_revenue),0)*100.0,2) as health_percent
FROM global_current_health c
JOIN global_sku_annual_revenue sar ON c.sku_id = sar.sku_id
WHERE c.current_stk_health IN ('CRITICAL: Out of Stock', 'DANGER: Below Safety Stock')
GROUP BY 1;
-- CRITICAL: Out of Stock    2.62
-- DANGER: Below Safety Stock    63.30
*/



-- 8. Dead Stock and Overstock (Where is capital being wasted?):
--    -> Flag the 13 SKUs never ordered (dead stock).
--    -> Separately calculate "months of cover" (current stock / average weekly demand) to flag SKUs sitting on 6+ months of stock. 
--    -> Multiply by unit price to get a currency figure for capital tied up unnecessarily. This is the kind of number a manager acts on.
-- SELECT * FROM global_over_stock WHERE months_of_cover>6.00 ORDER BY capital_tied_up desc;
-- 8.1 dead-stock
-- SELECT * FROM global_dead_stock;



/*
-- 9. Does Lead Time Predict Stockout Risk? 
--    -> Test it: Do SKUs with longer average lead times show up disproportionately in "below safety stock / out of stock" status? 
--    -> If yes, that's a supplier-negotiation conversation, not just a stock-level conversation.
SELECT current_stk_health, ROUND(AVG(avg_lead_time_days),2) as avg_lead_time_days, COUNT(current_stk_health) as count_current_stk_health
FROM global_current_health
GROUP BY 1;
*/


/*
-- 10. Operational Policy Recommendations:
--     -> Turn the ABC-XYZ matrix into an actual policy recommendation, not just a table.
--     -> e.g., AX = tight control/frequent review, AZ = high safety stock + closer supplier tracking, CZ = infrequent bulk review. 
--     -> This makes the classification meaningful rather than just being a chart.
SELECT
    CASE WHEN abc.ABC_Category='Category A' AND xyz.XYZ_classification = 'X_Stable' THEN 'Tight Control: Lean / Just-In-Time'
         WHEN abc.ABC_Category='Category A' AND xyz.XYZ_classification = 'Y_Medium' THEN 'Tight Control: Regular Review / Seasonal Forecast'
         WHEN abc.ABC_Category='Category A' AND xyz.XYZ_classification = 'Z_High' THEN 'High Risk: Aggressive Buffer / Close Supplier Tracking'
         WHEN abc.ABC_Category='Category B' AND xyz.XYZ_classification = 'X_Stable' THEN 'Standard Managed: Automated Reorder (Fixed ROP)'
         WHEN abc.ABC_Category='Category B' AND xyz.XYZ_classification = 'Y_Medium' THEN 'Standard Managed: Periodic Review'
         WHEN abc.ABC_Category='Category B' AND xyz.XYZ_classification = 'Z_High' THEN 'Standard Managed: Medium Safety Stock Cushion'
         WHEN abc.ABC_Category='Category C' AND xyz.XYZ_classification = 'X_Stable' THEN 'Low Priority: Automated Bulk Reorder'
         WHEN abc.ABC_Category='Category C' AND xyz.XYZ_classification = 'Y_Medium' THEN 'Low Priority: Infrequent Review'
         WHEN abc.ABC_Category='Category C' AND xyz.XYZ_classification = 'Z_High' THEN 'Low Priority: Run Lean / Consider Order-on-Demand'
    END as operational_policy_recommendation,
    abc.ABC_Category, 
    xyz.XYZ_classification,
    abc.sku_id, 
    abc.total_revenue,
    xyz.final_coef_of_var
FROM global_abc_classification abc
JOIN global_xyz_classification xyz ON abc.sku_id = xyz.sku_id
ORDER BY abc.ABC_Category ASC, xyz.XYZ_classification ASC, abc.total_revenue DESC;
*/