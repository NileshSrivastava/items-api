const { createApp } = require("./app");

const port = process.env.PORT || 3000;

createApp().listen(port, () => {
  console.log(`API listening on port ${port} (env: ${process.env.APP_ENV || "local"})`);
});
