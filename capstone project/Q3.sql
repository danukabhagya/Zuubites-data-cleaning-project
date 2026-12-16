-- CTE 1: Work out each kitchen's trading start date
-- If a kitchen opened after 1 Jan 2025, use its opening date;
-- otherwise start counting from 1 Jan 2025
WITH KitchenStart AS
(
    SELECT
        kitchen_id,
        kitchen_name,

        CASE
            WHEN CAST(opened_date AS DATE) > '2025-01-01' --
            THEN CAST(opened_date AS DATE)
            ELSE CAST('2025-01-01' AS DATE)
        END AS TradingStartDate

    FROM dbo.[Kitchens$]
),
-- CTE 2: Count how many days each kitchen was trading
-- up to 18 Dec 2025 (the end of our reporting period)
KitchenDays AS
(
    SELECT
        kitchen_id,
        kitchen_name,
        TradingStartDate,

        CASE
            WHEN TradingStartDate > '2025-12-18'
            THEN 0
            ELSE DATEDIFF(
                DAY,
                TradingStartDate,
                '2025-12-18'
            ) + 1
        END AS TradingDays

    FROM KitchenStart
),
-- CTE 3: Calculate net revenue per order
-- Net revenue = qty * unit price * (1 - discount)
-- Only includes delivered orders placed in 2025
OrderRevenue AS
(
    SELECT
        o.[Order ID],

        SUM(
            COALESCE(oi.[Qty clean], 1)
            * oi.[Unit Price Clean]
            * (
                1 - COALESCE(
                    CAST(
                        NULLIF(
                            LTRIM(RTRIM(o.[Discount Clean])),
                            ''
                        ) AS DECIMAL(9,4)
                    ),
                    0
                )
            )
        ) AS NetRevenue

    FROM dbo.[Orders_raw$] AS o

    INNER JOIN dbo.['order_items_raw $'] AS oi
        ON o.[Order ID] = oi.[Order ID]

    WHERE o.[Status Clean] = 'Delivered'
      AND o.[Clean Order Placed ] >= '2025-01-01'
      AND o.[Clean Order Placed ] < '2025-12-19'

    GROUP BY o.[Order ID]
),
-- CTE 4: Summarise each kitchen's performance
-- (orders placed, delivered, cancelled, net revenue, trading days)
KitchenSummary AS
(
    SELECT
        k.kitchen_id,
        k.kitchen_name,

        COUNT(o.[Order ID]) AS OrdersPlaced,

        SUM(
            CASE
                WHEN o.[Status Clean] = 'Delivered'
                THEN 1 ELSE 0
            END
        ) AS DeliveredOrders,

        SUM(
            CASE
                WHEN o.[Status Clean] = 'Cancelled'
                THEN 1 ELSE 0
            END
        ) AS CancelledOrders,

        CAST(
            SUM(
                CASE
                    WHEN o.[Status Clean] = 'Delivered'
                    THEN COALESCE(r.NetRevenue, 0)
                    ELSE 0
                END
            ) AS DECIMAL(18,2)
        ) AS NetRevenue,

        k.TradingDays

    FROM KitchenDays AS k
    -- Match orders to kitchens by name
    LEFT JOIN dbo.[Orders_raw$] AS o
        ON LTRIM(RTRIM(o.[Kitchen Clean])) =
           LTRIM(RTRIM(k.kitchen_name))

        AND o.[Clean Order Placed ] >= '2025-01-01'
        AND o.[Clean Order Placed ] < '2025-12-19'

    LEFT JOIN OrderRevenue AS r
        ON o.[Order ID] = r.[Order ID]

    GROUP BY
        k.kitchen_id,
        k.kitchen_name,
        k.TradingDays
)
-- Final output: rank kitchens by revenue per trading day
SELECT

    RANK() OVER (
        ORDER BY NetRevenue / NULLIF(TradingDays, 0) DESC
    ) AS KitchenRank,

    kitchen_name AS Kitchen,

    OrdersPlaced,

    DeliveredOrders,

    CAST(
        100.0 * DeliveredOrders /
        NULLIF(OrdersPlaced, 0)
        AS DECIMAL(10,2)
    ) AS DeliveredPercent,

    CAST(
        100.0 * CancelledOrders /
        NULLIF(OrdersPlaced, 0)
        AS DECIMAL(10,2)
    ) AS CancelledPercent,

    NetRevenue,

    CAST(
        NetRevenue / NULLIF(DeliveredOrders, 0)
        AS DECIMAL(18,2)
    ) AS AOV,

    TradingDays,

    CAST(
        NetRevenue / NULLIF(TradingDays, 0)
        AS DECIMAL(18,2)
    ) AS RevenuePerTradingDay

FROM KitchenSummary

ORDER BY KitchenRank;