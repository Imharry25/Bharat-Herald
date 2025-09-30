-- Business Request – 1: Monthly Circulation Drop Check 
-- Generate a report showing the top 3 months (2019–2024) where any city recorded the 
-- sharpest month-over-month decline in net_circulation.

WITH cte AS (
    SELECT 
    City_ID, DATE_FORMAT(Month,'%Y-%m') as month,
    SUM(net_circulation) as net_circulation,
    LAG(SUM(net_circulation),1) OVER (PARTITION BY City_ID ORDER BY DATE_FORMAT(Month, '%Y-%m')) as prev_net_circulation,
	(SUM(net_circulation) - LAG(SUM(net_circulation),1) OVER (PARTITION BY City_ID ORDER BY DATE_FORMAT(Month, '%Y-%m'))) AS MOM_decline
    FROM fact_print_sales 
    group by City_ID, DATE_FORMAT(Month, '%Y-%m')
    )

SELECT dc.city, month, net_circulation
FROM cte
JOIN dim_city dc ON cte.City_ID = dc.city_id
WHERE net_circulation < prev_net_circulation
ORDER BY MOM_decline ASC
LIMIT 3;


-- Business Request – 2: Yearly Revenue Concentration by Category 
-- Identify ad categories that contributed > 50% of total yearly ad revenue. 
-- Fields: year, category_name, category_revenue, total_revenue_year, pct_of_year_total 


WITH yearly_revenue AS (
    SELECT
	LEFT(quarter, 4) AS year,
	SUM(ad_revenue) AS total_yearly_revenue
    FROM fact_ad_revenue
    GROUP BY LEFT(quarter, 4)
),
category_revenue_per_year AS (
    SELECT
	ac.standard_ad_category as category_name,
	LEFT(ar.quarter, 4) AS year,
	SUM(ar.ad_revenue) AS category_revenue
    FROM fact_ad_revenue ar
    JOIN dim_ad_category ac ON ar.ad_category = ac.ad_category_id
    GROUP BY ac.standard_ad_category, LEFT(ar.quarter, 4)
)
SELECT
    crpy.year,
    crpy.category_name,
    crpy.category_revenue,
    yr.total_yearly_revenue,
    (crpy.category_revenue / yr.total_yearly_revenue) * 100 AS pct_of_year_total
FROM category_revenue_per_year crpy
JOIN yearly_revenue yr ON crpy.year = yr.year
WHERE (crpy.category_revenue / yr.total_yearly_revenue)> 0.50
ORDER BY crpy.year, pct_of_year_total DESC;



-- Business Request – 3: 2024 Print Efficiency Leaderboard 
-- For 2024, rank cities by print efficiency = net_circulation / copies_printed. Return top 5. 
-- Fields: city_name, copies_printed_2024, net_circulation_2024, efficiency_ratio = net_circulation_2024 / copies_printed_2024, efficiency_rank_2024

WITH cte AS (
    SELECT
	City_ID,
	SUM(Copies_Sold) AS copies_printed_2024,
	SUM(Net_Circulation) AS net_circulation_2024
    FROM fact_print_sales
    WHERE YEAR(Month) = 2024
    GROUP BY City_ID
)
SELECT
dc.city,
cte.copies_printed_2024,
cte.net_circulation_2024,
(cte.net_circulation_2024 / cte.copies_printed_2024) AS efficiency_ratio,
RANK() OVER (ORDER BY (cte.net_circulation_2024 / cte.copies_printed_2024) DESC) AS efficiency_rank_2024
FROM cte
JOIN dim_city dc ON cte.City_ID = dc.city_id
ORDER BY efficiency_rank_2024
LIMIT 5;



-- Business Request – 4 : Internet Readiness Growth (2021) 
-- For each city, compute the change in internet penetration from Q1-2021 to Q4-2021 
-- and identify the city with the highest improvement. 
-- Fields: city_name, internet_rate_q1_2021, internet_rate_q4_2021, delta_internet_rate = internet_rate_q4_2021 − internet_rate_q1_2021 

WITH cte AS (
    SELECT
	city_id,
	MAX(CASE WHEN quarter = '2021-Q1' THEN internet_penetration END) AS internet_rate_q1_2021,
	MAX(CASE WHEN quarter = '2021-Q4' THEN internet_penetration END) AS internet_rate_q4_2021
    FROM fact_city_readiness
    WHERE quarter IN ('2021-Q1', '2021-Q4')
    GROUP BY city_id
)
SELECT
dc.city,
cte.internet_rate_q1_2021,
cte.internet_rate_q4_2021,
ROUND(cte.internet_rate_q4_2021 - cte.internet_rate_q1_2021,2) AS delta_internet_rate
FROM cte
JOIN dim_city dc ON cte.city_id = dc.city_id
ORDER BY delta_internet_rate DESC;



-- Business Request – 5: Consistent Multi-Year Decline (2019→2024) 
-- Find cities where both net_circulation and ad_revenue decreased every year from 2019 through 2024 (strictly decreasing sequences). 
-- Fields: city_name, year, yearly_net_circulation, yearly_ad_revenue, is_declining_print (Yes/No per city over 2019–2024), is_declining_ad_revenue (Yes/No), is_declining_both (Yes/No)



WITH yearly_sales AS (
    SELECT
        dc.city,
        YEAR(ps.month) AS year,
        SUM(ps.net_circulation) AS yearly_net_circulation
    FROM fact_print_sales ps
    JOIN dim_city dc ON ps.City_ID = dc.city_id
    WHERE YEAR(month) BETWEEN 2019 AND 2024
    GROUP BY dc.city, YEAR(ps.month)
),
yearly_revenue AS (
    SELECT
        dc.city,
        LEFT(ar.quarter, 4) AS year,
        SUM(ar.ad_revenue) AS yearly_ad_revenue
    FROM fact_ad_revenue ar
    JOIN fact_print_sales ps ON ar.edition_id = ps.edition_ID
    JOIN dim_city dc ON ps.City_ID = dc.city_id 
    WHERE LEFT(ar.quarter, 4) BETWEEN 2019 AND 2024
    GROUP BY dc.city, LEFT(ar.quarter, 4)
),
yearly_trends AS (
    SELECT
        ys.city,
        ys.year,
        ys.yearly_net_circulation,
        yr.yearly_ad_revenue,
        LAG(ys.yearly_net_circulation, 1) OVER (PARTITION BY ys.city order by ys.year) AS prev_year_cir,
        LAG(yr.yearly_ad_revenue, 1) OVER (PARTITION BY yr.city order by yr.year) AS prev_year_revenue
    FROM yearly_sales ys
    JOIN yearly_revenue yr ON ys.city = yr.city AND ys.year = yr.year
)

    SELECT
        city,
        CASE WHEN yearly_net_circulation < prev_year_cir THEN 'Yes' ELSE 'No' END AS is_declining_print,
        CASE WHEN yearly_ad_revenue < prev_year_revenue THEN 'Yes' ELSE 'No' END AS is_declining_ad_revenue,
        CASE WHEN yearly_net_circulation < prev_year_cir AND yearly_ad_revenue < prev_year_revenue THEN 'Yes' ELSE 'No' END AS is_declining_both
    FROM yearly_trends;
    
    

-- Business Request – 6 : 2021 Readiness vs Pilot Engagement Outlier 
-- In 2021, identify the city with the highest digital readiness score but among the bottom 3 in digital pilot engagement. 
-- readiness_score = AVG(smartphone_rate, internet_rate, literacy_rate) 
-- “Bottom 3 engagement” uses the chosen engagement metric provided (e.g., engagement_rate, active_users, or sessions). 
-- Fields: city_name, readiness_score_2021, engagement_metric_2021, readiness_rank_desc, engagement_rank_asc, is_outlier (Yes/No)


WITH readiness AS (
    SELECT 
	city_id,
	AVG(literacy_rate + smartphone_penetration + internet_penetration)/3 AS readiness_score_2021
    FROM fact_city_readiness cr
    GROUP BY city_id
), 
engagement AS (
    SELECT 
        city_id,
        SUM(downloads_or_accesses) AS engagement_metric_2021
    FROM fact_digital_pilot_cleaned
    GROUP BY city_id
),
ranks as 
(SELECT 
    dc.city,
    r.readiness_score_2021,
    e.engagement_metric_2021,
    RANK() OVER (order by r.readiness_score_2021 DESC) AS readiness_rank_desc,
    RANK() OVER (order by e.engagement_metric_2021 ASC) AS engagement_rank_asc
FROM readiness r
JOIN engagement e ON r.city_id = e.city_id
JOIN dim_city dc ON r.city_id = dc.city_id)

select 
city,
    readiness_score_2021,
    engagement_metric_2021,
    readiness_rank_desc,
    engagement_rank_asc
from ranks
where readiness_rank_desc = 1 AND engagement_rank_asc <= 3;








