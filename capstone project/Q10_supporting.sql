
SET NOCOUNT ON;

DROP TABLE IF EXISTS #Q10_OrderSummary;

;WITH OrderDetails AS
(
    SELECT
        LTRIM(RTRIM(o.[Order ID])) AS OrderID,
        LTRIM(RTRIM(o.[Channel clean])) AS SalesChannel,
        CASE
            WHEN LTRIM(RTRIM(o.[Channel clean])) = 'Aggregator'
                THEN COALESCE(NULLIF(LTRIM(RTRIM(o.[Aggregator])), ''), 'Unknown')
            ELSE LTRIM(RTRIM(o.[Channel clean]))
        END AS ChannelDetail,
        COALESCE(TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean]), 1) AS Quantity,
        TRY_CONVERT(DECIMAL(12,2), oi.[Unit Price Clean]) AS UnitPrice,
        TRY_CONVERT(DECIMAL(12,2), m.[unit_cost]) AS UnitCost,
        COALESCE(TRY_CONVERT(DECIMAL(9,4), o.[Discount Clean]), 0) AS Discount,
        CASE
            WHEN m.[item_code] IS NULL
              OR TRY_CONVERT(DECIMAL(12,2), m.[unit_cost]) IS NULL
            THEN 1 ELSE 0
        END AS MissingMenuCost
    FROM dbo.[Orders_raw$] AS o
    INNER JOIN dbo.['order_items_raw $'] AS oi
        ON LTRIM(RTRIM(o.[Order ID])) = LTRIM(RTRIM(oi.[Order ID]))
    LEFT JOIN dbo.[menu_items_clean$] AS m
        ON LTRIM(RTRIM(oi.[Item Code])) = LTRIM(RTRIM(m.[item_code]))
    WHERE LTRIM(RTRIM(o.[Status Clean])) = 'Delivered'
      AND o.[Clean Order Placed ] >= '2024-01-01'
      AND o.[Clean Order Placed ] <  '2025-12-19'
      AND LTRIM(RTRIM(o.[Channel clean])) IN ('App', 'Web', 'Aggregator')
),
LineProfit AS
(
    SELECT
        *,
        Quantity * UnitPrice * (1 - Discount) AS NetRevenue,
        CASE
            WHEN MissingMenuCost = 0
            THEN Quantity * UnitPrice * (1 - Discount) - Quantity * UnitCost
            ELSE 0
        END AS GrossProfit
    FROM OrderDetails
),
OrderSummary AS
(
    -- One row per order: this prevents orders with multiple item lines
    -- from being counted more than once.
    SELECT
        OrderID,
        SalesChannel,
        ChannelDetail,
        SUM(NetRevenue) AS OrderNetRevenue,
        SUM(GrossProfit) AS GrossProfitOnKnownCostLines,
        SUM(MissingMenuCost) AS MissingCostLines,
        SUM(CASE WHEN MissingMenuCost = 1 THEN NetRevenue ELSE 0 END) AS RevenueOnMissingCostLines
    FROM LineProfit
    GROUP BY OrderID, SalesChannel, ChannelDetail
)
SELECT
    OrderID,
    SalesChannel,
    ChannelDetail,
    OrderNetRevenue,
    MissingCostLines,
    CASE WHEN MissingCostLines = 0 THEN 1 ELSE 0 END AS FullyCostedOrder,
    CASE WHEN MissingCostLines = 0 THEN OrderNetRevenue ELSE 0 END AS FullyCostedOrderRevenue,
    CASE WHEN MissingCostLines = 0 THEN GrossProfitOnKnownCostLines ELSE 0 END AS FullyCostedOrderGrossProfit,
    RevenueOnMissingCostLines
INTO #Q10_OrderSummary
FROM OrderSummary;

--Main comparison. Read the App and Aggregator rows for Q10; Web is shown separately. */
SELECT
    SalesChannel,
    COUNT(*) AS DeliveredOrders,
    CAST(SUM(OrderNetRevenue) AS DECIMAL(18,2)) AS TotalNetRevenue,
    CAST(SUM(OrderNetRevenue) / NULLIF(COUNT(*), 0) AS DECIMAL(18,2)) AS AverageOrderValue,
    SUM(FullyCostedOrder) AS FullyCostedOrders,
    COUNT(*) - SUM(FullyCostedOrder) AS OrdersWithMissingMenuCost,
    CAST(SUM(FullyCostedOrderRevenue) AS DECIMAL(18,2)) AS NetRevenueOnFullyCostedOrders,
    CAST(SUM(FullyCostedOrderGrossProfit) AS DECIMAL(18,2)) AS GrossProfitOnFullyCostedOrders,
    CAST(SUM(FullyCostedOrderGrossProfit) / NULLIF(SUM(FullyCostedOrder), 0) AS DECIMAL(18,2)) AS AverageGrossProfitPerFullyCostedOrder,
    CAST(100.0 * SUM(FullyCostedOrderGrossProfit) / NULLIF(SUM(FullyCostedOrderRevenue), 0) AS DECIMAL(10,2)) AS GrossMarginPercentOnFullyCostedOrders
FROM #Q10_OrderSummary
GROUP BY SalesChannel
ORDER BY CASE SalesChannel WHEN 'App' THEN 1 WHEN 'Aggregator' THEN 2 ELSE 3 END;

--Aggregator platform comparison - TukEats vs DashLK. 
SELECT
    ChannelDetail AS AggregatorPlatform,
    COUNT(*) AS DeliveredOrders,
    CAST(SUM(OrderNetRevenue) AS DECIMAL(18,2)) AS TotalNetRevenue,
    CAST(SUM(OrderNetRevenue) / NULLIF(COUNT(*), 0) AS DECIMAL(18,2)) AS AverageOrderValue,
    SUM(FullyCostedOrder) AS FullyCostedOrders,
    CAST(SUM(FullyCostedOrderGrossProfit) AS DECIMAL(18,2)) AS GrossProfitOnFullyCostedOrders,
    CAST(SUM(FullyCostedOrderGrossProfit) / NULLIF(SUM(FullyCostedOrder), 0) AS DECIMAL(18,2)) AS AverageGrossProfitPerFullyCostedOrder,
    CAST(100.0 * SUM(FullyCostedOrderGrossProfit) / NULLIF(SUM(FullyCostedOrderRevenue), 0) AS DECIMAL(10,2)) AS GrossMarginPercentOnFullyCostedOrders
FROM #Q10_OrderSummary
WHERE SalesChannel = 'Aggregator'
GROUP BY ChannelDetail
ORDER BY ChannelDetail;

-- Cost-data coverage, so missing menu costs are visible. 
SELECT
    SalesChannel,
    COUNT(*) AS OrdersWithMissingMenuCost,
    SUM(MissingCostLines) AS OrderLinesWithMissingMenuCost,
    CAST(SUM(RevenueOnMissingCostLines) AS DECIMAL(18,2)) AS RevenueOnLinesWithMissingMenuCost
FROM #Q10_OrderSummary
WHERE MissingCostLines > 0
GROUP BY SalesChannel
ORDER BY SalesChannel;

DROP TABLE IF EXISTS #Q10_OrderSummary;
