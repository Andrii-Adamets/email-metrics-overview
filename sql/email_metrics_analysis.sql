-- 1.Calculate account metrics
WITH
  account AS (
    SELECT
      s.date,
      sp.country,
      a.send_interval,
      a.is_verified,
      a.is_unsubscribed,
      COUNT(DISTINCT a.id) AS account_cnt
    FROM `DA.account` a
    JOIN `DA.account_session` ac
      ON a.id = ac.account_id
    JOIN `DA.session` s
      ON ac.ga_session_id = s.ga_session_id
    JOIN `DA.session_params` sp
      ON s.ga_session_id = sp.ga_session_id
    GROUP BY 1, 2, 3, 4, 5
  ),

  -- 2.Calculate email metrics
  email AS (
    SELECT
      date_add(s.date, INTERVAL es.sent_date day) AS date,
      sp.country,
      a.send_interval,
      a.is_verified,
      a.is_unsubscribed,
      COUNT(DISTINCT es.id_message) AS sent_msg,
      COUNT(DISTINCT eo.id_message) AS open_msg,
      COUNT(DISTINCT ev.id_message) AS visit_msg
    FROM `DA.email_sent` es
    LEFT JOIN `DA.email_open` eo
      ON es.id_message = eo.id_message
    LEFT JOIN `DA.email_visit` ev
      ON es.id_message = ev.id_message
    JOIN `DA.account` a
      ON es.id_account = a.id
    JOIN `DA.account_session` ac
      ON a.id = ac.account_id
    JOIN `DA.session` s
      ON ac.ga_session_id = s.ga_session_id
    JOIN `DA.session_params` sp
      ON s.ga_session_id = sp.ga_session_id
    GROUP BY 1, 2, 3, 4, 5
  ),

  -- 3.Combine account and email metrics
  full_union AS (
    SELECT
      date,
      country,
      send_interval,
      is_verified,
      is_unsubscribed,
      sum(account_cnt) AS account_cnt,
      sum(sent_msg) AS sent_msg,
      sum(open_msg) AS open_msg,
      sum(visit_msg) AS visit_msg
    FROM
      (
        SELECT
          date,
          country,
          send_interval,
          is_verified,
          is_unsubscribed,
          0 AS account_cnt,
          sent_msg,
          open_msg,
          visit_msg
        FROM
          email
        UNION DISTINCT
        SELECT
          date,
          country,
          send_interval,
          is_verified,
          is_unsubscribed,
          account_cnt,
          0 AS sent_msg,
          0 AS open_msg,
          0 AS visit_msg
        FROM account
      )
    GROUP BY 1, 2, 3, 4, 5
  ),

  -- 4.Calculate country-level totals
  total_metrics AS (
    SELECT
      date,
      country,
      send_interval,
      is_verified,
      is_unsubscribed,
      account_cnt,
      sent_msg,
      open_msg,
      visit_msg,
      sum(account_cnt)
        OVER (PARTITION BY country) AS total_country_account_cnt,
      sum(sent_msg) OVER (PARTITION BY country) AS total_country_sent_cnt
    FROM full_union
  ),

  -- 5.Rank countries by account and email volume
  rank_metrics AS (
    SELECT
      date,
      country,
      send_interval,
      is_verified,
      is_unsubscribed,
      account_cnt,
      sent_msg,
      open_msg,
      visit_msg,
      total_country_account_cnt,
      total_country_sent_cnt,
      dense_rank()
        OVER (ORDER BY total_country_account_cnt DESC)
        AS rank_total_country_account_cnt,
      dense_rank()
        OVER (ORDER BY total_country_sent_cnt DESC)
        AS rank_total_country_sent_cnt
    FROM total_metrics
  )

-- 6.Return data for the top countries
SELECT *
FROM rank_metrics
WHERE rank_total_country_account_cnt <= 10 OR rank_total_country_sent_cnt <= 10
ORDER BY date, country
