USE ZuuBites;
GO

SET LANGUAGE English;

-- 1. Define the three periods

;WITH Periods AS
(
    SELECT
        'Before' AS PeriodName,
        CAST('2025-04-01' AS DATE) AS StartDate,
        CAST('2025-07-01' AS DATE) AS EndDate

    UNION ALL

    SELECT
        'During',
        '2025-07-01',
        '2025-10-01'

    UNION ALL

    SELECT
        'After',
        '2025-10-01',
        '2025-12-19'
),

-- 2. Select orders within the three periods

PeriodOrders AS
(
    SELECT
        o.[Order ID] AS OrderID,

        o.[Clean Order Placed ] AS OrderPlaced,

        CAST(o.[Clean Order Placed ] AS DATE) AS OrderDate,

        LTRIM(RTRIM(o.[Status Clean])) AS OrderStatus,

        LTRIM(RTRIM(o.[Promo code Clean])) AS PromoCode,

        COALESCE(
            TRY_CONVERT(
                DECIMAL(9,4),
                NULLIF(LTRIM(RTRIM(o.[Discount Clean])), '')
            ),
            0
        ) AS Discount,

        p.PeriodName,

        DATEDIFF(DAY, p.StartDate, p.EndDate) AS PeriodDays,

        DATEDIFF(DAY, p.StartDate, p.EndDate) / 7.0
            AS PeriodWeeks,

        CASE
            WHEN DATENAME(
                WEEKDAY,
                o.[Clean Order Placed ]
            ) = 'Tuesday'
            THEN 'Tuesday'
            ELSE 'Other days'
        END AS DayType

    FROM dbo.[Orders_raw$] AS o

    INNER JOIN Periods AS p
        ON o.[Clean Order Placed ] >= p.StartDate
       AND o.[Clean Order Placed ] < p.EndDate
),

-- 3. Calculate sales and costs for each order

OrderTotals AS
(
    SELECT
        p.OrderID,

        COUNT(oi.[Order ID]) AS OrderLineCount,

        SUM(
            TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean])
            *
            TRY_CONVERT(DECIMAL(12,2), oi.[Unit Price Clean])
            *
            (1 - p.Discount)
        ) AS OrderNetRevenue,

        SUM(
            CASE
                WHEN m.item_code IS NOT NULL
                 AND m.unit_cost IS NOT NULL

                THEN
                    (
                        TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean])
                        *
                        TRY_CONVERT(DECIMAL(12,2), oi.[Unit Price Clean])
                        * (1 - p.Discount)
                    )
                    -
                    (
                        TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean])
                        *
                        TRY_CONVERT(DECIMAL(12,2), m.unit_cost)
                    )

                ELSE 0
            END
        ) AS KnownGrossProfit,

        SUM(
            CASE
                WHEN m.item_code IS NULL
                  OR m.unit_cost IS NULL
                THEN 1
                ELSE 0
            END
        ) AS MissingCostLines

    FROM PeriodOrders AS p

    LEFT JOIN dbo.['order_items_raw $'] AS oi
        ON p.OrderID = oi.[Order ID]

    LEFT JOIN dbo.[menu_items_clean$] AS m
        ON LTRIM(RTRIM(oi.[Item Code]))
         = LTRIM(RTRIM(m.item_code))

    GROUP BY p.OrderID
)

-- 4. Create one row per order for Excel

SELECT
    p.OrderID,
    p.OrderDate,
    p.PeriodName,
    p.DayType,
    p.PromoCode,

    p.PeriodDays,
    p.PeriodWeeks,

    1 AS OrdersPlaced,

    CASE
        WHEN p.OrderStatus = 'Delivered' THEN 1
        ELSE 0
    END AS DeliveredOrders,

    CASE
        WHEN p.PromoCode = 'KOTTUTUE' THEN 1
        ELSE 0
    END AS KOTTUTUEOrders,

    CASE
        WHEN p.OrderStatus = 'Delivered'
            THEN COALESCE(t.OrderNetRevenue, 0)
        ELSE 0
    END AS NetRevenue,

    CASE
        WHEN p.OrderStatus = 'Delivered'
         AND t.MissingCostLines = 0
         AND t.OrderLineCount > 0
            THEN t.OrderNetRevenue
        ELSE NULL
    END AS CostedNetRevenue,

    CASE
        WHEN p.OrderStatus = 'Delivered'
         AND t.MissingCostLines = 0
         AND t.OrderLineCount > 0
            THEN t.KnownGrossProfit
        ELSE NULL
    END AS GrossProfit,

    CASE
        WHEN p.OrderStatus = 'Delivered'
         AND t.MissingCostLines = 0
         AND t.OrderLineCount > 0
            THEN 1
        ELSE 0
    END AS FullyCostedDeliveredOrders,

    CASE
        WHEN p.OrderStatus = 'Delivered'
            THEN COALESCE(t.MissingCostLines, 0)
        ELSE 0
    END AS MissingMenuCostLines

FROM PeriodOrders AS p

LEFT JOIN OrderTotals AS t
    ON p.OrderID = t.OrderID

ORDER BY
    CASE p.PeriodName
        WHEN 'Before' THEN 1
        WHEN 'During' THEN 2
        WHEN 'After' THEN 3
    END,
    p.DayType,
    p.OrderDate;