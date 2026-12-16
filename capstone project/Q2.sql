
-- Cal trading days for each kitchen
;WITH KitchenDays AS
(
    SELECT
        kitchen_id AS KitchenID,
        kitchen_name AS KitchenName,
        opened_date AS OpenedDate,

        CASE
            WHEN opened_date > '2025-01-01'
                THEN opened_date
            ELSE CAST('2025-01-01' AS DATE)
        END AS TradingStartDate,

        CASE
            WHEN opened_date > '2025-12-18' THEN 0

            ELSE DATEDIFF(
                DAY,
                CASE
                    WHEN opened_date > '2025-01-01'
                        THEN opened_date
                    ELSE CAST('2025-01-01' AS DATE)
                END,
                CAST('2025-12-18' AS DATE)
            ) + 1
        END AS TradingDays

    FROM dbo.[Kitchens$]
),

-- Cal net revenue for each delivered order
OrderRevenue AS
(
    SELECT
        LTRIM(RTRIM(oi.[Order ID])) AS OrderID,

        SUM(
            COALESCE(
                TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean]),
                1
            )
            *
            TRY_CONVERT(DECIMAL(12,2), oi.[Unit Price Clean])
            *
            (
                1 - COALESCE(
                    TRY_CONVERT(
                        DECIMAL(9,4),
                        NULLIF(LTRIM(RTRIM(o.[Discount Clean])), '')
                    ),
                    0
                )
            )
        ) AS NetRevenue

    FROM dbo.[Orders_raw$] AS o

    INNER JOIN dbo.['order_items_raw $'] AS oi
        ON LTRIM(RTRIM(o.[Order ID]))
         = LTRIM(RTRIM(oi.[Order ID]))

    WHERE LTRIM(RTRIM(o.[Status Clean])) = 'Delivered'

      AND o.[Clean Order Placed ] >= '2025-01-01'
      AND o.[Clean Order Placed ] < '2025-12-19'

    GROUP BY
        LTRIM(RTRIM(oi.[Order ID]))
),

--Cal kitchen performance
KitchenSummary AS
(
    SELECT
        k.KitchenID,
        k.KitchenName,
        k.OpenedDate,
        k.TradingDays,

        COUNT(o.[Order ID]) AS OrdersPlaced,

        SUM(
            CASE
                WHEN o.[Status Clean] = 'Delivered'
                THEN 1
                ELSE 0
            END
        ) AS DeliveredOrders,

        SUM(
            CASE
                WHEN o.[Status Clean] = 'Cancelled'
                THEN 1
                ELSE 0
            END
        ) AS CancelledOrders,

        SUM(
            CASE
                WHEN o.[Status Clean] = 'Delivered'
                THEN COALESCE(r.NetRevenue, 0)
                ELSE 0
            END
        ) AS NetRevenue

    FROM KitchenDays AS k

    LEFT JOIN dbo.[Orders_raw$] AS o
        ON LTRIM(RTRIM(k.KitchenName))
         = LTRIM(RTRIM(o.[Kitchen Clean]))

       AND o.[Clean Order Placed ] >= '2025-01-01'
       AND o.[Clean Order Placed ] < '2025-12-19'

    LEFT JOIN OrderRevenue AS r
        ON LTRIM(RTRIM(o.[Order ID])) = r.OrderID

    GROUP BY
        k.KitchenID,
        k.KitchenName,
        k.OpenedDate,
        k.TradingDays
)

--results
SELECT

    RANK() OVER
    (
        ORDER BY
            1.0 * NetRevenue / NULLIF(TradingDays, 0) DESC
    ) AS KitchenRank,

    KitchenID,
    KitchenName,
    OpenedDate,

    CASE
        WHEN OpenedDate = (
            SELECT MAX(OpenedDate)
            FROM KitchenDays
        )
        THEN 'Newest kitchen'
        ELSE ''
    END AS KitchenNote,

    OrdersPlaced,
    DeliveredOrders,

    CAST(
        100.0 * DeliveredOrders
        / NULLIF(OrdersPlaced, 0)
        AS DECIMAL(10,2)
    ) AS DeliveredPercent,

    CAST(
        100.0 * CancelledOrders
        / NULLIF(OrdersPlaced, 0)
        AS DECIMAL(10,2)
    ) AS CancelledPercent,

    CAST(
        NetRevenue AS DECIMAL(18,2)
    ) AS NetRevenue,

    CAST(
        NetRevenue / NULLIF(DeliveredOrders, 0)
        AS DECIMAL(18,2)
    ) AS AOV,

    TradingDays,

    CAST(
        1.0 * NetRevenue / NULLIF(TradingDays, 0)
        AS DECIMAL(18,2)
    ) AS RevenuePerTradingDay

FROM KitchenSummary

ORDER BY KitchenRank, KitchenName;