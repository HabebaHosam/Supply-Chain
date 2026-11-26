USE supply_chain;
GO

-- 1) Supplier Risk
SELECT
    s.SupplierID,s.Supplier_Name,AVG(CAST(m.Supplier_Lead_Time AS FLOAT)) AS Avg_Lead_Time,AVG(m.Defect_Rates) AS Avg_Defect_Rate,
	SUM(CASE
        WHEN m.Inspection_Results = 'Fail' THEN 1
        ELSE 0
    END) * 100.0 / COUNT(*) AS Failure_Rate,
	CASE
        WHEN AVG(m.Defect_Rates) > 5
          OR AVG(CAST(m.Supplier_Lead_Time AS FLOAT)) > 30
          OR SUM(CASE WHEN m.Inspection_Results = 'Fail'
                      THEN 1 ELSE 0 END) * 100.0 / COUNT(*) > 20
        THEN 'At Risk'
        ELSE 'Normal'
    END AS Supplier_Status
FROM Fact_Manufacturing m
JOIN Dim_Supplier s
    ON m.SupplierID = s.SupplierID
GROUP BY
    s.SupplierID,
    s.Supplier_Name
ORDER BY
    Supplier_Status DESC,
    Avg_Defect_Rate DESC;

--2)average supplier lead time and defect rate by supplier
SELECT
    s.Supplier_Name,AVG(CAST(m.Supplier_Lead_Time AS FLOAT)) AS Avg_Supplier_Lead_Time,
    AVG(m.Defect_Rates) AS Avg_Defect_Rate,SUM(m.Production_Volumes) AS Total_Production_Volume
FROM Fact_Manufacturing m
JOIN Dim_Supplier s
    ON m.SupplierID = s.SupplierID
GROUP BY
    s.Supplier_Name
ORDER BY
    Avg_Supplier_Lead_Time,
    Avg_Defect_Rate;

--3) Supplier Quality Analysis
SELECT
    s.Supplier_Name,SUM(m.Production_Volumes) AS Total_Production_Volume,
    AVG(m.Defect_Rates) AS Avg_Defect_Rate,AVG(CAST(m.Supplier_Lead_Time AS FLOAT)) AS Avg_Lead_Time

FROM Fact_Manufacturing m
JOIN Dim_Supplier s
    ON m.SupplierID = s.SupplierID
GROUP BY
    s.Supplier_Name
ORDER BY
    Avg_Defect_Rate ASC,
    Total_Production_Volume DESC;

--4)Manufacturing Cost by Supplier by Product Type
SELECT
    s.Supplier_Name,pt.Product_Type,
    SUM(m.Manufacturing_Costs) AS Total_Manufacturing_Cost,SUM(m.Production_Volumes) AS Total_Production_Volume,
    AVG(m.Manufacturing_Costs) AS Avg_Manufacturing_Cost
FROM Fact_Manufacturing m
JOIN Dim_Supplier s
    ON m.SupplierID = s.SupplierID
JOIN Dim_Product p
    ON m.SKU = p.SKU
JOIN Dim_ProductType pt
    ON p.ProductTypeID = pt.ProductTypeID
GROUP BY
    s.Supplier_Name,
    pt.Product_Type
ORDER BY
    Total_Manufacturing_Cost DESC;

--5)Inspection results across supliers
SELECT
    s.Supplier_Name,m.Inspection_Results,
    COUNT(*) AS Inspection_Count,
	COUNT(*) * 100.0 /
        SUM(COUNT(*)) OVER (
            PARTITION BY s.Supplier_Name
        ) AS Inspection_Percentage
FROM Fact_Manufacturing m
JOIN Dim_Supplier s
    ON m.SupplierID = s.SupplierID
GROUP BY
    s.Supplier_Name,
    m.Inspection_Results
ORDER BY
    s.Supplier_Name,
    Inspection_Count DESC;

--6)SKUs velocity
WITH SalesVelocity AS (
    SELECT
        p.SKU,
        SUM(s.Number_of_Products_Sold) AS Total_Units_Sold,
        SUM(s.Number_of_Products_Sold) / 90.0 AS Daily_Sales_Velocity
	FROM Fact_Sales s
    JOIN Dim_Product p
        ON s.SKU = p.SKU
    JOIN Dim_Date d
        ON s.OrderDateKey = d.DateKey
	WHERE d.[Date] >= (
        SELECT DATEADD(DAY, -89, MAX([Date]))
        FROM Dim_Date
    )
	GROUP BY
        p.SKU
)
SELECT
    SKU,Total_Units_Sold,Daily_Sales_Velocity,
	CASE
        WHEN Total_Units_Sold >= 600 THEN 'Fast'
        WHEN Total_Units_Sold >= 300 THEN 'Medium'
        ELSE 'Slow'
    END AS Movement_Category
FROM SalesVelocity
ORDER BY Total_Units_Sold DESC;

--7)ABC classification
WITH ProductRevenue AS (
    SELECT p.SKU, SUM(s.Revenue_Generated) AS Total_Revenue
	FROM Fact_Sales s JOIN Dim_Product p ON s.SKU = p.SKU
	GROUP BY p.SKU
),
RevenueContribution AS (
    SELECT SKU,Total_Revenue,
	Total_Revenue * 100.0 /SUM(Total_Revenue) OVER () AS Revenue_Percentage,
	SUM(Total_Revenue) OVER (
            ORDER BY Total_Revenue DESC, SKU
            ROWS UNBOUNDED PRECEDING
        ) * 100.0 /SUM(Total_Revenue) OVER () AS Cumulative_Percentage
	FROM ProductRevenue
)
SELECT
    SKU,Total_Revenue,Revenue_Percentage,Cumulative_Percentage,
	CASE
        WHEN Cumulative_Percentage <= 80 THEN 'A'
        WHEN Cumulative_Percentage <= 95 THEN 'B'
        ELSE 'C'
    END AS ABC_Category
FROM RevenueContribution
ORDER BY Total_Revenue DESC;

--8)location stockout risk
WITH LatestInventory AS (
    SELECT i.SKU, i.LocationID, i.Stock_Levels, i.Order_Quantities,
	ROW_NUMBER() OVER (
            PARTITION BY i.SKU, i.LocationID
            ORDER BY i.SnapshotDateKey DESC
        ) AS rn
	FROM Fact_Inventory i
)
SELECT l.City, l.Country,
    COUNT(*) AS Total_SKUs, SUM(i.Stock_Levels) AS Total_Stock,
	SUM(CASE
        WHEN i.Stock_Levels = 0 THEN 1
        ELSE 0
    END) AS Out_Of_Stock_SKUs,
	SUM(CASE
        WHEN i.Stock_Levels > 0
         AND i.Stock_Levels < i.Order_Quantities
        THEN 1
        ELSE 0
    END) AS Low_Stock_SKUs
FROM LatestInventory i
JOIN Dim_Location l
    ON i.LocationID = l.LocationID
WHERE i.rn = 1
GROUP BY l.City, l.Country
ORDER BY
    Out_Of_Stock_SKUs DESC,
    Low_Stock_SKUs DESC,
    Total_Stock ASC;

--9)Days of Supply & Order Lead Time
WITH DailySales AS (
    SELECT SKU, SUM(Number_of_Products_Sold) / 90.0 AS Avg_Daily_Sales
	FROM Fact_Sales s
    JOIN Dim_Date d
    ON s.OrderDateKey = d.DateKey
	WHERE d.[Date] >= (
        SELECT DATEADD(DAY, -89, MAX([Date]))
        FROM Dim_Date
    )
	GROUP BY SKU
),
LatestInventory AS (
    SELECT *,
    ROW_NUMBER() OVER (
            PARTITION BY SKU, LocationID
            ORDER BY SnapshotDateKey DESC
    ) AS rn
	FROM Fact_Inventory
)
SELECT pt.Product_Type, l.City,
	AVG(CAST(i.Stock_Levels AS FLOAT)) AS Avg_Stock_Level,
	AVG(CAST(i.Order_Lead_Time AS FLOAT)) AS Avg_Order_Lead_Time,
	AVG(
        CAST(i.Stock_Levels AS FLOAT) /
        NULLIF(ds.Avg_Daily_Sales, 0)
    ) AS Avg_Days_Of_Supply
FROM LatestInventory i
JOIN Dim_Product p
    ON i.SKU = p.SKU
JOIN Dim_ProductType pt
    ON p.ProductTypeID = pt.ProductTypeID
JOIN Dim_Location l
    ON i.LocationID = l.LocationID
LEFT JOIN DailySales ds
    ON i.SKU = ds.SKU
WHERE i.rn = 1
GROUP BY
    pt.Product_Type,
    l.City
ORDER BY Avg_Days_Of_Supply ASC;

--10)SKUs Below Typical Order Quantity (In-Full risk)?
WITH LatestInventory AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY SKU, LocationID
            ORDER BY SnapshotDateKey DESC
        ) AS rn
	FROM Fact_Inventory
)
SELECT COUNT(DISTINCT SKU) AS Total_SKUs, 
	COUNT(DISTINCT CASE
        WHEN Stock_Levels < Order_Quantities
        THEN SKU
    END
	) AS SKUs_Below_Order_Quantity,
	COUNT(DISTINCT CASE
        WHEN Stock_Levels >= Order_Quantities
        THEN SKU
    END) AS SKUs_At_Sufficient_Stock
FROM LatestInventory
WHERE rn = 1;

--11)Revenue & Units by Product Type and SKU
SELECT pt.Product_Type,p.SKU,
	SUM(s.Revenue_Generated) AS Total_Revenue,
    SUM(s.Number_of_Products_Sold) AS Total_Units_Sold
FROM Fact_Sales s
JOIN Dim_Product p
    ON s.SKU = p.SKU
JOIN Dim_ProductType pt
    ON p.ProductTypeID = pt.ProductTypeID
GROUP BY
    pt.Product_Type,
    p.SKU
ORDER BY
    Total_Revenue DESC,
    Total_Units_Sold DESC;

--12)What is the revenue and volume contribution of A vs B vs C items?
WITH ProductSales AS (
    SELECT SKU,
        SUM(Revenue_Generated) AS Total_Revenue,
        SUM(Number_of_Products_Sold) AS Total_Units
	FROM Fact_Sales
	GROUP BY SKU
),
ABC AS (
    SELECT SKU, Total_Revenue, Total_Units,
	SUM(Total_Revenue) OVER (
            ORDER BY Total_Revenue DESC, SKU
            ROWS UNBOUNDED PRECEDING
        ) * 100.0 /
        SUM(Total_Revenue) OVER () AS Cumulative_Revenue_Percentage
	FROM ProductSales
),
Classified AS (
    SELECT *,
        CASE
            WHEN Cumulative_Revenue_Percentage <= 80 THEN 'A'
            WHEN Cumulative_Revenue_Percentage <= 95 THEN 'B'
            ELSE 'C'
        END AS ABC_Category
	FROM ABC
)
SELECT
    ABC_Category,
	SUM(Total_Revenue) AS Total_Revenue,
    SUM(Total_Units) AS Total_Units,
	SUM(Total_Revenue) * 100.0 /
        (SELECT SUM(Total_Revenue) FROM ProductSales)
        AS Revenue_Contribution_Percentage,
	SUM(Total_Units) * 100.0 /
        (SELECT SUM(Total_Units) FROM ProductSales)
        AS Volume_Contribution_Percentage
FROM Classified
GROUP BY ABC_Category
ORDER BY ABC_Category;

--13)High Defect Products Relative to Revenue
WITH Manufacturing AS (
    SELECT SKU,
        AVG(Defect_Rates) AS Avg_Defect_Rate,
        SUM(Production_Volumes) AS Total_Production,
        SUM(CASE
            WHEN Inspection_Results = 'Fail' THEN 1
            ELSE 0
        END) AS Failed_Inspections
	FROM Fact_Manufacturing
	GROUP BY SKU
),
Sales AS (
    SELECT	SKU, SUM(Revenue_Generated) AS Total_Revenue
	FROM Fact_Sales
	GROUP BY SKU
)
SELECT p.SKU, s.Total_Revenue, m.Total_Production, m.Avg_Defect_Rate, m.Failed_Inspections,
	CASE
        WHEN m.Avg_Defect_Rate > 5
             AND s.Total_Revenue > 0
        THEN 'High Priority'
        WHEN m.Avg_Defect_Rate > 3
        THEN 'Medium Priority'
        ELSE 'Low Priority'
    END AS Quality_improvment_priority
FROM Manufacturing m
JOIN Sales s
    ON m.SKU = s.SKU
JOIN Dim_Product p
    ON p.SKU = m.SKU
ORDER BY
    m.Avg_Defect_Rate DESC,
    s.Total_Revenue DESC;

--14)Availability vs Units Sold Correlation
WITH ProductTypeData AS (
    SELECT
        pt.Product_Type,
        AVG(CAST(s.Availability AS FLOAT)) AS Avg_Availability,
        AVG(CAST(s.Number_of_Products_Sold AS FLOAT)) AS Avg_Units_Sold
	FROM Fact_Sales s
    JOIN Dim_Product p
        ON s.SKU = p.SKU
    JOIN Dim_ProductType pt
        ON p.ProductTypeID = pt.ProductTypeID
	GROUP BY
        pt.Product_Type,
        s.SKU
)
SELECT
    Product_Type,
	(
        COUNT(*) * SUM(Avg_Availability * Avg_Units_Sold)
        - SUM(Avg_Availability) * SUM(Avg_Units_Sold)
    )
    /
    NULLIF(
        SQRT(
            (
                COUNT(*) * SUM(Avg_Availability * Avg_Availability)
                - POWER(SUM(Avg_Availability), 2)
            )
            *
            (
                COUNT(*) * SUM(Avg_Units_Sold * Avg_Units_Sold)
                - POWER(SUM(Avg_Units_Sold), 2)
            )
        ),
        0
    ) AS Availability_Sales_Correlation
FROM ProductTypeData
GROUP BY Product_Type;

--15)Average Selling Price & Price Bands
WITH ProductPrices AS (
    SELECT pt.Product_Type, p.SKU,
	SUM(s.Revenue_Generated) /
        NULLIF(SUM(s.Number_of_Products_Sold), 0)
        AS Average_Selling_Price
	FROM Fact_Sales s
    JOIN Dim_Product p
        ON s.SKU = p.SKU
    JOIN Dim_ProductType pt
        ON p.ProductTypeID = pt.ProductTypeID
	GROUP BY
        pt.Product_Type,
        p.SKU
)
SELECT
    Product_Type,
	CASE
        WHEN Average_Selling_Price < 50 THEN 'Low'
        WHEN Average_Selling_Price < 100 THEN 'Medium'
        ELSE 'High'
    END AS Price_Band,
	COUNT(*) AS Number_Of_SKUs,
    AVG(Average_Selling_Price) AS Avg_Selling_Price
FROM ProductPrices
GROUP BY Product_Type,
    CASE
        WHEN Average_Selling_Price < 50 THEN 'Low'
        WHEN Average_Selling_Price < 100 THEN 'Medium'
        ELSE 'High'
    END
ORDER BY
    Product_Type,
    Avg_Selling_Price;

--20)Shipping Time & Logistics Cost
SELECT
    c.Carrier_Name,t.Transportation_Mode,
	COUNT(*) AS Total_Shipments,
	AVG(CAST(sh.Shipping_Times AS FLOAT))
        AS Avg_Shipping_Time_Days,
	SUM(sh.Shipping_Costs)
        AS Total_Shipping_Cost,
	SUM(sh.Transportation_Costs)
        AS Total_Transportation_Cost,
	SUM(sh.Shipping_Costs + sh.Transportation_Costs)
        AS Total_Logistics_Cost
FROM Fact_Shipping sh
JOIN Dim_Carrier c
    ON sh.CarrierID = c.CarrierID
JOIN Dim_Transportation t
    ON sh.TransportID = t.TransportID
GROUP BY
    c.Carrier_Name,
    t.Transportation_Mode
ORDER BY
    Total_Logistics_Cost DESC;
--24)Logistics Cost as Percentage of Revenue
WITH Logistics AS (
    SELECT
        SUM(Shipping_Costs + Transportation_Costs) AS Total_Logistics_Cost
		FROM Fact_Shipping
),
Sales AS (
    SELECT SUM(Revenue_Generated) AS Total_Revenue
	FROM Fact_Sales
)
SELECT l.Total_Logistics_Cost, s.Total_Revenue,
	l.Total_Logistics_Cost * 100.0 /
        NULLIF(s.Total_Revenue, 0)
        AS Logistics_Cost_Percentage
FROM Logistics l
CROSS JOIN Sales s;
--25)High Revenue (A) but Slow Movers or High Defect
WITH ProductSales AS (
    SELECT SKU,
        SUM(Revenue_Generated) AS Total_Revenue,
        SUM(Number_of_Products_Sold) AS Total_Units
	FROM Fact_Sales
	GROUP BY SKU
),
ABC AS (
    SELECT *,
	SUM(Total_Revenue) OVER (
            ORDER BY Total_Revenue DESC, SKU
            ROWS UNBOUNDED PRECEDING
        ) * 100.0 /
        SUM(Total_Revenue) OVER () AS Cumulative_Percentage
		FROM ProductSales
),
ProductClassification AS (
    SELECT *,
	CASE
		WHEN Cumulative_Percentage <= 80 THEN 'A'
        WHEN Cumulative_Percentage <= 95 THEN 'B'
        ELSE 'C'
    END AS ABC_Category,
	CASE
        WHEN Total_Units >= 20 THEN 'Fast'
        WHEN Total_Units >= 10 THEN 'Medium'
        ELSE 'Slow'
    END AS Movement_Category
	FROM ABC
),
Manufacturing AS (
    SELECT SKU,
        AVG(Defect_Rates) AS Avg_Defect_Rate
		FROM Fact_Manufacturing
		GROUP BY SKU
),
Inventory AS (
    SELECT SKU,
        SUM(Stock_Levels) AS Current_Stock
	FROM (
        SELECT *,
            ROW_NUMBER() OVER (
                PARTITION BY SKU, LocationID
                ORDER BY SnapshotDateKey DESC
            ) AS rn
	FROM Fact_Inventory
    ) x
	WHERE rn = 1
	GROUP BY SKU
)
SELECT p.SKU, p.Total_Revenue, p.Total_Units, p.ABC_Category, p.Movement_Category, m.Avg_Defect_Rate, i.Current_Stock,
	CASE
        WHEN p.Movement_Category = 'Slow'
         AND m.Avg_Defect_Rate > 5
            THEN 'Slow Mover & High Defect'
		WHEN p.Movement_Category = 'Slow'
            THEN 'Slow Mover'
		WHEN m.Avg_Defect_Rate > 5
            THEN 'High Defect'
	END AS Risk_Reason
FROM ProductClassification p
LEFT JOIN Manufacturing m
    ON p.SKU = m.SKU
LEFT JOIN Inventory i
    ON p.SKU = i.SKU
WHERE p.ABC_Category = 'A'
  AND (
      p.Movement_Category = 'Slow'
      OR m.Avg_Defect_Rate > 5
 )
ORDER BY
    p.Total_Revenue DESC;