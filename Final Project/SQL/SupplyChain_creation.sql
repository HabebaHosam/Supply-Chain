-- =====================================================================
-- Supply Chain Star Schema
-- STEP 1: edit @DataFolder in section 3 to the folder holding your CSVs.
-- STEP 2: run the whole script in SSMS (F5).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. DATABASE
-- ---------------------------------------------------------------------
IF DB_ID(N'supply_chain') IS NULL
    CREATE DATABASE supply_chain;
GO
USE supply_chain;
GO

-- ---------------------------------------------------------------------
-- 2. TABLES (re-runnable: drops existing tables first, facts before dims)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS Fact_Shipping, Fact_Manufacturing, Fact_Inventory, Fact_Sales,
                     Procurement_Orders, Dim_Date, Dim_Transportation, Dim_Carrier,
                     Dim_Location, Dim_Supplier, Dim_Product, Dim_ProductType;
GO

-- ---------------------------------------------------------------------
-- DIMENSIONS
-- ---------------------------------------------------------------------

CREATE TABLE Dim_ProductType (
    ProductTypeID   INT          NOT NULL,
    Product_Type    VARCHAR(50)  NOT NULL,
    CONSTRAINT PK_Dim_ProductType PRIMARY KEY (ProductTypeID),
    CONSTRAINT UQ_Dim_ProductType_Name UNIQUE (Product_Type)
);

CREATE TABLE Dim_Product (
    SKU                    VARCHAR(20)   NOT NULL,
    ProductTypeID          INT           NOT NULL,
    Price                  DECIMAL(10,2) NOT NULL,
    Customer_Demographics  VARCHAR(30)   NOT NULL,
    CONSTRAINT PK_Dim_Product PRIMARY KEY (SKU),
    CONSTRAINT FK_Product_ProductType FOREIGN KEY (ProductTypeID)
        REFERENCES Dim_ProductType (ProductTypeID)
);

CREATE TABLE Dim_Supplier (
    SupplierID      INT          NOT NULL,
    Supplier_Name   VARCHAR(50)  NOT NULL,
    CONSTRAINT PK_Dim_Supplier PRIMARY KEY (SupplierID),
    CONSTRAINT UQ_Dim_Supplier_Name UNIQUE (Supplier_Name)
);

CREATE TABLE Dim_Location (
    LocationID  INT          NOT NULL,
    City        VARCHAR(50)  NOT NULL,
    Country     VARCHAR(50)  NOT NULL,
    CONSTRAINT PK_Dim_Location PRIMARY KEY (LocationID),
    CONSTRAINT UQ_Dim_Location_City UNIQUE (City, Country)
);

CREATE TABLE Dim_Carrier (
    CarrierID     INT          NOT NULL,
    Carrier_Name  VARCHAR(50)  NOT NULL,
    CONSTRAINT PK_Dim_Carrier PRIMARY KEY (CarrierID),
    CONSTRAINT UQ_Dim_Carrier_Name UNIQUE (Carrier_Name)
);

CREATE TABLE Dim_Transportation (
    TransportID          INT          NOT NULL,
    Transportation_Mode  VARCHAR(20)  NOT NULL,
    Route                VARCHAR(20)  NOT NULL,
    CONSTRAINT PK_Dim_Transportation PRIMARY KEY (TransportID),
    CONSTRAINT UQ_Dim_Transportation UNIQUE (Transportation_Mode, Route)
);

CREATE TABLE Dim_Date (
    DateKey   INT       NOT NULL,   -- YYYYMMDD, e.g. 20241101
    [Date]    DATE      NOT NULL,
    Day       SMALLINT  NOT NULL,
    Month     SMALLINT  NOT NULL,
    Quarter   SMALLINT  NOT NULL,
    Year      SMALLINT  NOT NULL,
    CONSTRAINT PK_Dim_Date PRIMARY KEY (DateKey),
    CONSTRAINT UQ_Dim_Date_Date UNIQUE ([Date])
);

-- ---------------------------------------------------------------------
-- FACT TABLES
-- ---------------------------------------------------------------------

CREATE TABLE Fact_Sales (
    SalesID                  INT           NOT NULL,
    SKU                      VARCHAR(20)   NOT NULL,
    OrderDateKey             INT           NOT NULL,
    Number_of_Products_Sold  INT           NOT NULL,
    Revenue_Generated        DECIMAL(12,2) NOT NULL,
    Availability             INT           NOT NULL,   -- score 0-100
    CONSTRAINT PK_Fact_Sales PRIMARY KEY (SalesID),
    CONSTRAINT FK_Sales_Product FOREIGN KEY (SKU)          REFERENCES Dim_Product (SKU),
    CONSTRAINT FK_Sales_Date    FOREIGN KEY (OrderDateKey) REFERENCES Dim_Date (DateKey)
);

CREATE TABLE Fact_Inventory (
    InventoryID       INT          NOT NULL,
    SKU               VARCHAR(20)  NOT NULL,
    LocationID        INT          NOT NULL,
    SnapshotDateKey   INT          NOT NULL,
    Stock_Levels      INT          NOT NULL,
    Order_Quantities  INT          NOT NULL,
    Order_Lead_Time   INT          NOT NULL,   -- days
    CONSTRAINT PK_Fact_Inventory PRIMARY KEY (InventoryID),
    CONSTRAINT FK_Inventory_Product  FOREIGN KEY (SKU)             REFERENCES Dim_Product (SKU),
    CONSTRAINT FK_Inventory_Location FOREIGN KEY (LocationID)      REFERENCES Dim_Location (LocationID),
    CONSTRAINT FK_Inventory_Date     FOREIGN KEY (SnapshotDateKey) REFERENCES Dim_Date (DateKey)
);

CREATE TABLE Fact_Manufacturing (
    ManufacturingID          INT           NOT NULL,
    SKU                      VARCHAR(20)   NOT NULL,
    SupplierID               INT           NOT NULL,
    LocationID               INT           NOT NULL,
    ProductionDateKey        INT           NOT NULL,
    Supplier_Lead_Time       INT           NOT NULL,   -- days
    Production_Volumes       INT           NOT NULL,
    Manufacturing_Lead_Time  INT           NOT NULL,   -- days
    Manufacturing_Costs      DECIMAL(10,2) NOT NULL,
    Inspection_Results       VARCHAR(10)   NOT NULL,   -- Pass / Fail / Pending
    Defect_Rates             DECIMAL(8,4)  NOT NULL,   -- percent
    CONSTRAINT PK_Fact_Manufacturing PRIMARY KEY (ManufacturingID),
    CONSTRAINT FK_Mfg_Product  FOREIGN KEY (SKU)               REFERENCES Dim_Product (SKU),
    CONSTRAINT FK_Mfg_Supplier FOREIGN KEY (SupplierID)        REFERENCES Dim_Supplier (SupplierID),
    CONSTRAINT FK_Mfg_Location FOREIGN KEY (LocationID)        REFERENCES Dim_Location (LocationID),
    CONSTRAINT FK_Mfg_Date     FOREIGN KEY (ProductionDateKey) REFERENCES Dim_Date (DateKey),
    CONSTRAINT CK_Mfg_Inspection CHECK (Inspection_Results IN ('Pass','Fail','Pending'))
);

CREATE TABLE Fact_Shipping (
    ShipmentID            INT           NOT NULL,
    SKU                   VARCHAR(20)   NOT NULL,
    CarrierID             INT           NOT NULL,
    TransportID           INT           NOT NULL,
    ShipDateKey           INT           NOT NULL,
    Shipping_Times        INT           NOT NULL,   -- days
    Shipping_Costs        DECIMAL(10,2) NOT NULL,
    Transportation_Costs  DECIMAL(10,2) NOT NULL,
    CONSTRAINT PK_Fact_Shipping PRIMARY KEY (ShipmentID),
    CONSTRAINT FK_Ship_Product   FOREIGN KEY (SKU)         REFERENCES Dim_Product (SKU),
    CONSTRAINT FK_Ship_Carrier   FOREIGN KEY (CarrierID)   REFERENCES Dim_Carrier (CarrierID),
    CONSTRAINT FK_Ship_Transport FOREIGN KEY (TransportID) REFERENCES Dim_Transportation (TransportID),
    CONSTRAINT FK_Ship_Date      FOREIGN KEY (ShipDateKey) REFERENCES Dim_Date (DateKey)
);

-- ---------------------------------------------------------------------
-- FLAT TABLE (Procurement_Orders.csv)
-- Pre-joined / denormalised view of the same data (one row per SKU).
-- Kept standalone with no foreign keys, since it repeats dimension values.
-- ---------------------------------------------------------------------

CREATE TABLE Procurement_Orders (
    Procurement_Order_ID          INT           NOT NULL,
    SKU                           VARCHAR(20)   NOT NULL,
    Product_Type                  VARCHAR(50)   NOT NULL,
    LocationID                    INT           NOT NULL,
    City                          VARCHAR(50)   NOT NULL,
    Order_Quantity                INT           NOT NULL,
    Order_Lead_Time_Days          INT           NOT NULL,
    Stock_Level                   INT           NOT NULL,
    SupplierID                    INT           NOT NULL,
    Supplier_Name                 VARCHAR(50)   NOT NULL,
    Supplier_Lead_Time_Days       INT           NOT NULL,
    Production_Volume             INT           NOT NULL,
    Manufacturing_Lead_Time_Days  INT           NOT NULL,
    Manufacturing_Cost            DECIMAL(10,2) NOT NULL,
    Inspection_Results            VARCHAR(10)   NOT NULL,
    Defect_Rate_Pct               DECIMAL(8,4)  NOT NULL,
    Units_Sold                    INT           NOT NULL,
    Revenue                       DECIMAL(12,2) NOT NULL,
    CONSTRAINT PK_Procurement_Orders PRIMARY KEY (Procurement_Order_ID)
);



-- ---------------------------------------------------------------------
-- 4. VERIFY ROW COUNTS (expected: Dim_Date 400, Dim_Product 100,
--    every fact table 100, Procurement_Orders 100)
-- ---------------------------------------------------------------------
SELECT 'Dim_ProductType' AS tbl, COUNT(*) AS n FROM Dim_ProductType      -- 3
UNION ALL SELECT 'Dim_Product',        COUNT(*) FROM Dim_Product          -- 100
UNION ALL SELECT 'Dim_Supplier',       COUNT(*) FROM Dim_Supplier         -- 5
UNION ALL SELECT 'Dim_Location',       COUNT(*) FROM Dim_Location         -- 5
UNION ALL SELECT 'Dim_Carrier',        COUNT(*) FROM Dim_Carrier          -- 3
UNION ALL SELECT 'Dim_Transportation', COUNT(*) FROM Dim_Transportation   -- 12
UNION ALL SELECT 'Dim_Date',           COUNT(*) FROM Dim_Date             -- 400
UNION ALL SELECT 'Fact_Sales',         COUNT(*) FROM Fact_Sales           -- 100
UNION ALL SELECT 'Fact_Inventory',     COUNT(*) FROM Fact_Inventory       -- 100
UNION ALL SELECT 'Fact_Manufacturing', COUNT(*) FROM Fact_Manufacturing   -- 100
UNION ALL SELECT 'Fact_Shipping',      COUNT(*) FROM Fact_Shipping        -- 100
UNION ALL SELECT 'Procurement_Orders', COUNT(*) FROM Procurement_Orders;  -- 100
GO

-- Test join: revenue by product type
SELECT pt.Product_Type, SUM(s.Revenue_Generated) AS Revenue
FROM Fact_Sales s
JOIN Dim_Product p      ON p.SKU = s.SKU
JOIN Dim_ProductType pt ON pt.ProductTypeID = p.ProductTypeID
GROUP BY pt.Product_Type;
GO

