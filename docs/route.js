// Set this to the operator-controlled HTTPS origin once the tunnel is connected.
const adminOrigin = "";
if(adminOrigin){
 const server = new URL(adminOrigin);
 if(server.protocol === "https:" && server.origin === adminOrigin){
  location.replace(new URL("/admin",server));
 }
}
