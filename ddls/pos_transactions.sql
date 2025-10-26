CREATE SCHEMA pos;

CREATE TABLE pos.transactions (
	transaction_id VARCHAR(20),
	timestamp TIMESTAMP WITHOUT TIME ZONE, 
	store_id VARCHAR(20), 
	store_name VARCHAR(50),
    cashier_id VARCHAR(20), 
	cashier_name VARCHAR(50), 
	num_items INT, 
	total FLOAT,
	kinesis_arrival_timestamp TIMESTAMP WITHOUT TIME ZONE,
	created_on_dt TIMESTAMP WITHOUT TIME ZONE
)