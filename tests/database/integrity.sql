SELECT CONCAT('[{"operation":"orders","rows":', COUNT(*),
              ',"distinctKeys":', COUNT(DISTINCT o.order_no),
              ',"linkedRows":', COUNT(c.id), '}]')
FROM jpl_orders o LEFT JOIN jpl_customers c ON c.id = o.customer_id;
