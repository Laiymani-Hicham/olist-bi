-- OLIST BI - TABLE D'APPRENTISSAGE
-- Une ligne par commande livrée, avec uniquement des informations connues à la livraison.
-- Les mesures viennent de l'entrepôt (dw). Le mode de paiement et la date de réponse à l'avis
-- viennent de staging, car ils sont au niveau commande et exclus de la table de faits.
-- note, mecontent et deja_note ne sont jamais des variables explicatives.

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
        -- 1 si tous les vendeurs sont dans l'État du client. Un État inconnu compte comme différent.
        BOOL_AND(COALESCE(gc.state = gv.state AND gc.state <> '??', false))::integer AS meme_etat,
        COALESCE(MAX(gc.state), '??')                  AS etat_client,
        -- Catégorie de l'article le plus cher de la commande
        (ARRAY_AGG(p.product_category_name_english
                   ORDER BY f.price DESC, f.order_item_id))[1] AS categorie,
        MAX(f.review_score)                            AS note
    FROM dw.fact_sales f
    JOIN dw.dim_order_status s ON s.status_key = f.status_key
    JOIN dw.dim_date d         ON d.date_key = f.purchase_date_key
    JOIN dw.dim_product p      ON p.product_key = f.product_key
    LEFT JOIN dw.dim_geography gc ON gc.geography_key = f.customer_geography_key
    LEFT JOIN dw.dim_geography gv ON gv.geography_key = f.seller_geography_key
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
),
reponse AS (
    -- Le client avait-il déjà répondu à l'enquête avant de recevoir son colis ?
    SELECT
        r.order_id,
        BOOL_OR(r.review_answer_timestamp < o.delivered_customer_date) AS deja_note
    FROM staging.order_reviews r
    JOIN staging.orders o ON o.order_id = r.order_id
    GROUP BY r.order_id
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
         WHEN c.note <= 2 THEN 1 ELSE 0 END            AS mecontent,
    COALESCE(r.deja_note, false)                       AS deja_note
FROM commande c
LEFT JOIN paiement p ON p.order_id = c.order_id
LEFT JOIN reponse r ON r.order_id = c.order_id
ORDER BY c.date_achat, c.order_id;
