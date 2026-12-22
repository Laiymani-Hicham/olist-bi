-- OLIST BI - TABLE D'APPRENTISSAGE
-- Une ligne par commande livrée, avec uniquement des informations connues à la livraison.
-- Les mesures viennent de l'entrepôt (dw). Le mode de paiement vient de staging,
-- car les paiements sont au niveau commande et exclus de la table de faits.

WITH commande AS (
    SELECT
        f.order_id,
        MIN(d.full_date)                               AS date_achat,
        MAX(f.delivery_delay_days)                     AS delai_livraison_jours,
        MAX(f.delay_days)                              AS retard_jours,
        SUM(f.price)                                   AS prix_total,
        SUM(f.freight_value)                           AS frais_port,
        COUNT(*)                                       AS nb_articles,
        COUNT(DISTINCT f.seller_key)                   AS nb_vendeurs,
        BOOL_AND(gc.state = gv.state)::integer         AS meme_etat,
        MAX(gc.state)                                  AS etat_client,
        -- Catégorie de l'article le plus cher de la commande
        (ARRAY_AGG(p.product_category_name_english
                   ORDER BY f.price DESC, f.order_item_id))[1] AS categorie,
        MAX(f.review_score)                            AS note
    FROM dw.fact_sales f
    JOIN dw.dim_order_status s ON s.status_key = f.status_key
    JOIN dw.dim_date d         ON d.date_key = f.purchase_date_key
    JOIN dw.dim_product p      ON p.product_key = f.product_key
    JOIN dw.dim_geography gc   ON gc.geography_key = f.customer_geography_key
    JOIN dw.dim_geography gv   ON gv.geography_key = f.seller_geography_key
    WHERE s.order_status = 'delivered'
      AND f.delivery_date_key IS NOT NULL
    GROUP BY f.order_id
),
paiement AS (
    SELECT
        order_id,
        -- Mode de paiement du montant le plus élevé
        (ARRAY_AGG(payment_type
                   ORDER BY payment_value DESC, payment_sequential))[1] AS mode_paiement,
        MAX(payment_installments)                      AS nb_echeances
    FROM staging.order_payments
    GROUP BY order_id
)
SELECT
    c.order_id,
    c.date_achat,
    c.etat_client,
    c.delai_livraison_jours,
    c.retard_jours,
    c.prix_total::float8                               AS prix_total,
    c.frais_port::float8                               AS frais_port,
    c.nb_articles,
    c.nb_vendeurs,
    c.meme_etat,
    c.categorie,
    COALESCE(p.mode_paiement, 'inconnu')               AS mode_paiement,
    COALESCE(p.nb_echeances, 1)                        AS nb_echeances,
    c.note,
    CASE WHEN c.note IS NULL THEN NULL
         WHEN c.note <= 2 THEN 1 ELSE 0 END            AS mecontent
FROM commande c
LEFT JOIN paiement p ON p.order_id = c.order_id
ORDER BY c.date_achat, c.order_id;
