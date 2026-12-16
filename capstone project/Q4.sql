-- Pull each delivered order line with quantity, price, cost and discount

WITH ItemLines AS
(
    SELECT
        m.category AS Category,
        m.item_code AS ItemCode,
        m.item_name AS ItemName,

        TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean]) AS Quantity,
        TRY_CONVERT(DECIMAL(12,2), oi.[Unit Price Clean]) AS UnitPrice,
        TRY_CONVERT(DECIMAL(12,2), m.unit_cost) AS UnitCost,

        COALESCE(
            TRY_CONVERT(
                DECIMAL(9,4),
                NULLIF(LTRIM(RTRIM(o.[Discount Clean])), '')
            ),
            0
        ) AS Discount

    FROM dbo.[Orders_raw$] AS o

    INNER JOIN dbo.['order_items_raw $'] AS oi
        ON LTRIM(RTRIM(o.[Order ID]))
         = LTRIM(RTRIM(oi.[Order ID]))

    INNER JOIN dbo.[menu_items_clean$] AS m
        ON LTRIM(RTRIM(oi.[Item Code]))
         = LTRIM(RTRIM(m.item_code))

    WHERE LTRIM(RTRIM(o.[Status Clean])) = 'Delivered'
      AND o.[Clean Order Placed ] >= '2025-01-01'
      AND o.[Clean Order Placed ] < '2025-12-19'
),
-- Total units sold, net revenue and gross profit per item
ItemProfit AS
(
    SELECT
        Category,
        ItemCode,
        ItemName,

        SUM(Quantity) AS UnitsSold,

        SUM(
            Quantity * UnitPrice * (1 - Discount)
        ) AS NetRevenue,

        SUM(
            (Quantity * UnitPrice * (1 - Discount))
            - (Quantity * UnitCost)
        ) AS GrossProfit

    FROM ItemLines

    GROUP BY
        Category,
        ItemCode,
        ItemName
),
-- Add total gross profit for each category
CategoryProfit AS
(
    SELECT
        *,

        SUM(GrossProfit) OVER
        (
            PARTITION BY Category
        ) AS TotalCategoryGrossProfit

    FROM ItemProfit
),
-- Rank items within each category by gross profit
RankedItems AS
(
    SELECT
        *,

        ROW_NUMBER() OVER
        (
            PARTITION BY Category
            ORDER BY GrossProfit DESC
        ) AS ItemRank

    FROM CategoryProfit
)
-- Show top 3 items per category with margin and share
SELECT
    Category,
    ItemRank,
    ItemCode,
    ItemName,
    UnitsSold,

    CAST(NetRevenue AS DECIMAL(18,2)) AS NetRevenue,
    CAST(GrossProfit AS DECIMAL(18,2)) AS GrossProfit,

    CAST(
        100.0 * GrossProfit / NULLIF(NetRevenue, 0)
        AS DECIMAL(10,2)
    ) AS MarginPercent,

    CAST(
        100.0 * GrossProfit
        / NULLIF(TotalCategoryGrossProfit, 0)
        AS DECIMAL(10,2)
    ) AS CategoryGrossProfitShare

FROM RankedItems

WHERE ItemRank <= 3

ORDER BY Category, ItemRank;
-- Find menu items that had no delivered orders in the period
SELECT
    m.item_code AS ItemCode,
    m.item_name AS ItemName,
    m.category AS Category

FROM dbo.[menu_items_clean$] AS m

WHERE NOT EXISTS
(
    SELECT 1

    FROM dbo.['order_items_raw $'] AS oi

    INNER JOIN dbo.[Orders_raw$] AS o
        ON LTRIM(RTRIM(oi.[Order ID]))
         = LTRIM(RTRIM(o.[Order ID]))

    WHERE LTRIM(RTRIM(oi.[Item Code]))
        = LTRIM(RTRIM(m.item_code))

      AND LTRIM(RTRIM(o.[Status Clean])) = 'Delivered'

      AND o.[Clean Order Placed ] >= '2025-01-01'
      AND o.[Clean Order Placed ] < '2025-12-19'
)

ORDER BY
    m.category,
    m.item_name;