/**
 * Created by Syed Afzal
 */
require("./config/config");

const {
  Histogram,
  Registry,
  collectDefaultMetrics,
} = require("prom-client");
const express = require("express");
const path = require("path");
const cookieParser = require("cookie-parser");
const bodyParser = require("body-parser");
const cors = require("cors");
const db = require("./db");

const app = express();
const registry = new Registry();

// Collect Node.js runtime metrics
collectDefaultMetrics({ register: registry });

// Define HTTP request duration metric
const requestDuration = new Histogram({
  name: "todo_http_request_duration_seconds",
  help: "Duration of todo API requests in seconds",
  labelNames: ["method", "status_code"],
  registers: [registry],
});

// Middleware to measure API request duration
app.use("/api", (req, res, next) => {
  const stopTimer = requestDuration.startTimer({
    method: req.method,
  });

  res.once("finish", () => {
    stopTimer({
      status_code: String(res.statusCode),
    });
  });

  next();
});

//connection from db here
db.connect(app);

app.use(cors());
app.use(bodyParser.json());
app.use(bodyParser.urlencoded({ extended: false }));
app.use(cookieParser());
app.use(express.static(path.join(__dirname, "public")));

//  adding routes
require("./routes")(app);

app.on("ready", () => {
  app.listen(3000, () => {
    console.log("Server is up on port", 3000);
  });
});

// adding metrics
app.get("/metrics", async (req, res, next) => {
  try {
    res.set("Content-Type", registry.contentType);
    res.send(await registry.metrics());
  } catch (error) {
    next(error);
  }
});

module.exports = app;
