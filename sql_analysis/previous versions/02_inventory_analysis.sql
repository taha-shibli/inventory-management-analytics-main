-- ====================================================================
-- INVENTORY MANAGEMENT CAPSTONE: ANALYSIS ROADMAP & BLUPEPRINT
-- ====================================================================
SELECT * from inventory_management.stock LIMIT 10;
-- 1. Prioritization: Which SKUs generate most of the revenue? 
--    -> (ABC classification via cumulative revenue %)
with the_foundation AS  ( 
	SELECT s.sku_id, coalesce(ROUND(SUM(p.order_qty * s.unit_price),2),0) as total_revenue
    FROM stock s
    LEFT JOIN past_orders p
    ON s.sku_id = p.sku_id
    GROUP BY 1
),
the_math AS  (
	SELECT sku_id, total_revenue, SUM(total_revenue) OVER (ORDER BY total_revenue desc) as cum_sum, (SUM(total_revenue) OVER (ORDER BY total_revenue desc)/SUM(total_revenue) OVER ())*100 AS cum_sum_percent
	FROM the_foundation
)
SELECT sku_id, total_revenue, cum_sum_percent,
 CASE
	WHEN cum_sum_percent<=80 then 'Category A'
	WHEN cum_sum_percent<=95 then 'Category B'
	ELSE 'Category C' 
End AS `ABC_Category`
FROM the_math
ORDER BY total_revenue DESC;

-- 2. Predictability: Which SKUs have stable vs volatile weekly demand? 
--    -> (XYZ via coefficient of variation)

-- WHAT IS THE AVERAGE WEEKLY ORDERS FOR A PARTICULAR SKU
-- FOR THAT AVERAGE WHAT IS THE STANDARD DEVIATION OF THAT PARTCOULAR SKU
-- YOU WILL HAVE TO GROUP THEM BY SKU and then see how average and standard deviation is on a weekly basis
-- all this can be done using the past_orders table as you can see it clearly
with total_weekly_volume as ( 
	select sku_id, extract(Week from order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
	Select sku_id, AVG(SUM_order_qty) as avg_order_qty, stddev_samp(SUM_order_qty) as stddev_order_qty, stddev_samp(SUM_order_qty)/AVG(SUM_order_qty) as final_coef_of_var
    from total_weekly_volume
    group by 1
)
select sku_id, ROUND(final_coef_of_var, 2) AS final_coef_of_var, case
							when final_coef_of_var <= 0.2 then 'Stable'
							WHEN final_coef_of_var <= 0.5 then 'Medium'
							ELSE 'High'
						   end as `XYZ_classification`
from coef_of_var;

-- 3. Combined Risk View: Cross ABC x XYZ into a 9-cell matrix. 
--    -> Note: AZ items (high value, unpredictable) need very different handling than CX items (low value, stable).
-- 1. REVENUE METRICS FOUNDATION
WITH the_foundation AS ( 
    SELECT s.sku_id, COALESCE(ROUND(SUM(p.order_qty * s.unit_price),2),0) as total_revenue
    FROM inventory_management.stock s
    LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id
    GROUP BY 1
),
the_math AS (
    SELECT 
        sku_id, 
        total_revenue, 
        SUM(total_revenue) OVER (ORDER BY total_revenue DESC) as cum_sum, 
        SUM(total_revenue) OVER (ORDER BY total_revenue DESC) / SUM(total_revenue) OVER () AS cum_sum_percent
    FROM the_foundation
),
-- 2. VOLATILITY METRICS FOUNDATION
total_weekly_volume AS ( 
    SELECT sku_id, EXTRACT(WEEK FROM order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
    SELECT 
        sku_id, 
        AVG(SUM_order_qty) as avg_order_qty, 
        STDDEV_SAMP(SUM_order_qty) as stddev_order_qty, 
        STDDEV_SAMP(SUM_order_qty) / AVG(SUM_order_qty) as final_coef_of_var
    FROM total_weekly_volume
    GROUP BY 1
),
-- 3. LABEL ASSIGNMENTS
ABC_table AS ( 
    SELECT sku_id, total_revenue, cum_sum_percent,
    CASE
        WHEN cum_sum_percent <= 0.80 then 'Category A'
        WHEN cum_sum_percent <= 0.95 then 'Category B'
        ELSE 'Category C' 
    END AS ABC_Category
    FROM the_math
),
XYZ_table AS (
    SELECT sku_id, ROUND(final_coef_of_var, 2) AS final_coef_of_var, 
    CASE
        WHEN final_coef_of_var IS NULL THEN 'Z_High' -- Safety handle for single-week order spikes
        WHEN final_coef_of_var <= 0.2 then 'X_Stable'
        WHEN final_coef_of_var <= 0.5 then 'Y_Medium'
        ELSE 'Z_High'
    END AS XYZ_classification
    FROM coef_of_var
)
-- 4. THE FINAL MATRIX JOIN
SELECT 
    abc.ABC_Category, 
    xyz.XYZ_classification,
    abc.sku_id, 
    abc.total_revenue,
    xyz.final_coef_of_var
FROM ABC_table abc
JOIN XYZ_table xyz ON abc.sku_id = xyz.sku_id
ORDER BY abc.ABC_Category ASC, xyz.XYZ_classification ASC, abc.total_revenue DESC;

-- 4. Stock Policy: What should safety stock and reorder point be per SKU, 
--    -> Given its demand variability and supplier lead time?
-- reorder point is = daily demand * avg_ lead time + safety stock
-- SS = Z * StandDev * SQRT(Lead_Time)
with total_weekly_volume AS ( 
    SELECT sku_id, EXTRACT(WEEK FROM order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
    SELECT 
        sku_id, 
        AVG(SUM_order_qty) as avg_order_qty, 
        STDDEV_SAMP(SUM_order_qty) as stddev_order_qty, 
        STDDEV_SAMP(SUM_order_qty) / AVG(SUM_order_qty) as final_coef_of_var
    FROM total_weekly_volume
    GROUP BY 1
),
safety_stock AS ( 
	SELECT c.sku_id, c.avg_order_qty, s.avg_lead_time_days, ROUND(1.65 * c.stddev_order_qty * sqrt(s.avg_lead_time_days/7),2) as safety_stock_level
    from coef_of_var c
    JOIN inventory_management.stock s
    ON c.sku_id = s.sku_id
)
SELECT sku_id, safety_stock_level, ROUND((avg_order_qty * (avg_lead_time_days/7)) + safety_stock_level,2) as reorder_point
FROM safety_stock s;


Select EXTRACT(week from order_date) as weeeek, sum(order_qty) as sum_Qty from inventory_management.past_orders WHERE sku_id = '1116CA' group by 1 order by 2 desc;
select avg_lead_time_days from inventory_management.stock WHERE sku_id = '1116CA';
-- 5. Current Health: Which SKUs are out of stock, below safety stock, or fine right now?
with total_weekly_volume AS ( 
    SELECT sku_id, EXTRACT(WEEK FROM order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
    SELECT 
        sku_id, 
        AVG(SUM_order_qty) as avg_order_qty, 
        STDDEV_SAMP(SUM_order_qty) as stddev_order_qty, 
        STDDEV_SAMP(SUM_order_qty) / AVG(SUM_order_qty) as final_coef_of_var
    FROM total_weekly_volume
    GROUP BY 1
),
safety_stock AS ( 
	SELECT c.sku_id, c.avg_order_qty, s.avg_lead_time_days, ROUND(1.65 * c.stddev_order_qty * sqrt(s.avg_lead_time_days/7),2) as safety_stock_level
    from coef_of_var c
    JOIN inventory_management.stock s
    ON c.sku_id = s.sku_id
),
reorder_point AS(
	SELECT sku_id, safety_stock_level, ROUND((avg_order_qty * (avg_lead_time_days/7)) + safety_stock_level,2) as reorder_point
	FROM safety_stock 
)
SELECT r.sku_id, s.current_stock_qty , r.safety_stock_level, r.reorder_point,
		CASE
			WHEN s.current_stock_qty = 0 THEN 'CRITICAL: Out of Stock'
            WHEN s.current_stock_qty <=  r.safety_stock_level THEN 'DANGER: Below Safety Stock'
            WHEN s.current_stock_qty <=  r.reorder_point THEN 'ACTION: Place Order (Below ROP)'
            ELSE 'Healthy: Sufficient Stock'
				END AS current_stk_health
from reorder_point r
JOIN inventory_management.stock s
ON r.sku_id = s.sku_id
ORDER BY CASE
			WHEN s.current_stock_qty = 0 THEN 1
            WHEN s.current_stock_qty <=  r.safety_stock_level THEN 2
            WHEN s.current_stock_qty <=  r.reorder_point THEN 3
            ELSE 4
		 END ASC;
-- 6. Efficiency: How fast is inventory turning over, and where is it slow?
select p.sku_id, ROUND(SUM(p.order_qty)/NULLIF(MAX(s.current_stock_qty),0),2) as itr, ROUND((MAX(s.current_stock_qty)/NULLIF(SUM(p.order_qty),0))*365,2) as days_of_cover
FROM inventory_management.past_orders p
JOIN inventory_management.stock s
ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1
ORDER BY itr desc, days_of_cover asc;
-- ITR : Higher the itr the higher the rate at which inventory gets burnt
-- daysofcover : the days for how long the stock is going to last

SELECT * FROM inventory_management.past_orders WHERE sku_id='3551CA' order by order_date;
SELECT * FROM inventory_management.stock LIMIT 10;
SELECT * FROM inventory_management.past_orders order by order_date;
select min(order_date), max(order_date) FROM inventory_management.past_orders;

select current_stock_qty from inventory_management.stock where sku_id = '1161AA';
-- 7. Revenue at Risk (Not Just SKU Count):
--    -> The original dashboard says "284 SKUs need reordering." That's not that useful on its own. 
--    -> Better: What % of total annual revenue is currently sitting in out-of-stock or below-safety-stock SKUs? 
--    -> A stockout on a $5 item and a stockout on an A-class item are not equally urgent — weight the risk by revenue.
with total_weekly_volume AS ( 
    SELECT sku_id, EXTRACT(WEEK FROM order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
    SELECT 
        sku_id, 
        AVG(SUM_order_qty) as avg_order_qty, 
        STDDEV_SAMP(SUM_order_qty) as stddev_order_qty, 
        STDDEV_SAMP(SUM_order_qty) / AVG(SUM_order_qty) as final_coef_of_var
    FROM total_weekly_volume
    GROUP BY 1
),
safety_stock AS ( 
	SELECT c.sku_id, c.avg_order_qty, s.avg_lead_time_days, ROUND(1.65 * c.stddev_order_qty * sqrt(s.avg_lead_time_days/7),2) as safety_stock_level
    from coef_of_var c
    JOIN inventory_management.stock s
    ON c.sku_id = s.sku_id
),
reorder_point AS(
	SELECT sku_id, safety_stock_level, ROUND((avg_order_qty * (avg_lead_time_days/7)) + safety_stock_level,2) as reorder_point
	FROM safety_stock 
),
current_health AS (
SELECT r.sku_id, s.current_stock_qty , r.safety_stock_level, r.reorder_point,
		CASE
			WHEN s.current_stock_qty = 0 THEN 'CRITICAL: Out of Stock'
            WHEN s.current_stock_qty <=  r.safety_stock_level THEN 'DANGER: Below Safety Stock'
            WHEN s.current_stock_qty <=  r.reorder_point THEN 'ACTION: Place Order (Below ROP)'
            ELSE 'Healthy: Sufficient Stock'
				END AS current_stk_health
from reorder_point r
JOIN inventory_management.stock s
ON r.sku_id = s.sku_id
ORDER BY CASE
			WHEN s.current_stock_qty = 0 THEN 1
            WHEN s.current_stock_qty <=  r.safety_stock_level THEN 2
            WHEN s.current_stock_qty <=  r.reorder_point THEN 3
            ELSE 4
		 END ASC
),
sku_annual_revenue AS (
SELECT p.sku_id, SUM(p.order_qty * s.unit_price) as sku_total_Revenue
FROM inventory_management.past_orders p
JOIN inventory_management.stock s
ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1
)
SELECT c.current_stk_health, ROUND(SUM(sar.sku_total_Revenue) / NULLIF((SELECT SUM(sku_total_Revenue) FROM sku_annual_revenue),0)*100.0,2) as health_percent
FROM current_health c
JOIN sku_annual_revenue sar
ON c.sku_id = sar.sku_id
WHERE c.current_stk_health = 'CRITICAL: Out of Stock'
GROUP BY 1
UNION ALL 
SELECT c.current_stk_health, ROUND(SUM(sar.sku_total_Revenue) / NULLIF((SELECT SUM(sku_total_Revenue) FROM sku_annual_revenue),0)*100.0,2) as health_percent
FROM current_health c
JOIN sku_annual_revenue sar
ON c.sku_id = sar.sku_id
WHERE c.current_stk_health = 'DANGER: Below Safety Stock'
GROUP BY 1;
-- CRITICAL: Out of Stock	2.62
-- DANGER: Below Safety Stock	63.30

-- 8. Dead Stock and Overstock (Where is capital being wasted?):
--    -> Flag the 13 SKUs never ordered (dead stock).
--    -> Separately calculate "months of cover" (current stock / average weekly demand) to flag SKUs sitting on 6+ months of stock. 
--    -> Multiply by unit price to get a currency figure for capital tied up unnecessarily. This is the kind of number a manager acts on.
WITH dead_stock as (
SELECT s.sku_id, s.current_stock_qty, ROUND(s.current_stock_qty * s.unit_price,2) as dead_stock_price FROM inventory_management.stock s LEFT join inventory_management.past_orders p ON s.sku_id = p.sku_id WHERE p.sku_id IS NULL
),
over_stock AS (
SELECT p.sku_id, ROUND((MAX(current_stock_qty)/SUM(p.order_qty))*12,2) as months_of_cover, ROUND(MAX(current_stock_qty)*MAX(s.unit_price),2) as capital_tied_up
FROM inventory_management.past_orders p
JOIN inventory_management.stock s
ON p.sku_id = s.sku_id
WHERE p.order_date BETWEEN '2019-06-13' AND '2020-06-13'
GROUP BY 1
)
Select * from over_stock where months_of_cover>6.00 order by capital_tied_up desc;

-- 9. Does Lead Time Predict Stockout Risk? 
--    -> Test it: Do SKUs with longer average lead times show up disproportionately in "below safety stock / out of stock" status? 
--    -> If yes, that's a supplier-negotiation conversation, not just a stock-level conversation.
with total_weekly_volume AS ( 
    SELECT sku_id, EXTRACT(WEEK FROM order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
    SELECT 
        sku_id, 
        AVG(SUM_order_qty) as avg_order_qty, 
        STDDEV_SAMP(SUM_order_qty) as stddev_order_qty, 
        STDDEV_SAMP(SUM_order_qty) / AVG(SUM_order_qty) as final_coef_of_var
    FROM total_weekly_volume
    GROUP BY 1
),
safety_stock AS ( 
	SELECT c.sku_id, c.avg_order_qty, s.avg_lead_time_days, ROUND(1.65 * c.stddev_order_qty * sqrt(s.avg_lead_time_days/7),2) as safety_stock_level
    from coef_of_var c
    JOIN inventory_management.stock s
    ON c.sku_id = s.sku_id
),
reorder_point AS(
	SELECT sku_id, safety_stock_level, ROUND((avg_order_qty * (avg_lead_time_days/7)) + safety_stock_level,2) as reorder_point
	FROM safety_stock 
),
current_health AS (
SELECT r.sku_id, s.current_stock_qty , s.avg_lead_time_days, r.safety_stock_level, r.reorder_point,
		CASE
			WHEN s.current_stock_qty = 0 THEN 'CRITICAL: Out of Stock'
            WHEN s.current_stock_qty <=  r.safety_stock_level THEN 'DANGER: Below Safety Stock'
            WHEN s.current_stock_qty <=  r.reorder_point THEN 'ACTION: Place Order (Below ROP)'
            ELSE 'Healthy: Sufficient Stock'
				END AS current_stk_health
from reorder_point r
JOIN inventory_management.stock s
ON r.sku_id = s.sku_id
ORDER BY CASE
			WHEN s.current_stock_qty = 0 THEN 1
            WHEN s.current_stock_qty <=  r.safety_stock_level THEN 2
            WHEN s.current_stock_qty <=  r.reorder_point THEN 3
            ELSE 4
		 END ASC
)
SELECT current_stk_health, ROUND(AVG(avg_lead_time_days),2) as avg_lead_time_days, COUNT(current_stk_health) as count_current_stk_health
FROM current_health
group by 1;
-- 10. Operational Policy Recommendations:
--     -> Turn the ABC-XYZ matrix into an actual policy recommendation, not just a table.
--     -> e.g., AX = tight control/frequent review, AZ = high safety stock + closer supplier tracking, CZ = infrequent bulk review. 
--     -> This makes the classification meaningful rather than just being a chart.

WITH the_foundation AS ( 
    SELECT s.sku_id, COALESCE(ROUND(SUM(p.order_qty * s.unit_price),2),0) as total_revenue
    FROM inventory_management.stock s
    LEFT JOIN inventory_management.past_orders p ON s.sku_id = p.sku_id
    GROUP BY 1
),
the_math AS (
    SELECT 
        sku_id, 
        total_revenue, 
        SUM(total_revenue) OVER (ORDER BY total_revenue DESC) as cum_sum, 
        SUM(total_revenue) OVER (ORDER BY total_revenue DESC) / SUM(total_revenue) OVER () AS cum_sum_percent
    FROM the_foundation
),
-- 2. VOLATILITY METRICS FOUNDATION
total_weekly_volume AS ( 
    SELECT sku_id, EXTRACT(WEEK FROM order_date) as week, ROUND(SUM(order_qty),2) as SUM_order_qty
    FROM inventory_management.past_orders
    GROUP BY 1,2
),
coef_of_var AS (
    SELECT 
        sku_id, 
        AVG(SUM_order_qty) as avg_order_qty, 
        STDDEV_SAMP(SUM_order_qty) as stddev_order_qty, 
        STDDEV_SAMP(SUM_order_qty) / AVG(SUM_order_qty) as final_coef_of_var
    FROM total_weekly_volume
    GROUP BY 1
),
-- 3. LABEL ASSIGNMENTS
ABC_table AS ( 
    SELECT sku_id, total_revenue, cum_sum_percent,
    CASE
        WHEN cum_sum_percent <= 0.80 then 'Category A'
        WHEN cum_sum_percent <= 0.95 then 'Category B'
        ELSE 'Category C' 
    END AS ABC_Category
    FROM the_math
),
XYZ_table AS (
    SELECT sku_id, ROUND(final_coef_of_var, 2) AS final_coef_of_var, 
    CASE
        WHEN final_coef_of_var IS NULL THEN 'Z_High' -- Safety handle for single-week order spikes
        WHEN final_coef_of_var <= 0.2 then 'X_Stable'
        WHEN final_coef_of_var <= 0.5 then 'Y_Medium'
        ELSE 'Z_High'
    END AS XYZ_classification
    FROM coef_of_var
)
-- 4. THE FINAL MATRIX JOIN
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
FROM ABC_table abc
JOIN XYZ_table xyz ON abc.sku_id = xyz.sku_id
ORDER BY abc.ABC_Category ASC, xyz.XYZ_classification ASC, abc.total_revenue DESC;