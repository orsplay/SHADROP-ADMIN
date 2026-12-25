select cron.schedule('shadrop-portals-prices','*/30 * * * *','select shadrop_internal.poll_portals()');
