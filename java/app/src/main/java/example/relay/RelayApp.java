package example.relay;

import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.dao.DataAccessException;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.web.bind.annotation.*;

@SpringBootApplication
public class RelayApp {
    public static void main(String[] args) {
        SpringApplication.run(RelayApp.class, args);
    }
}

@RestController
class OrdersController {
    public record Order(int id, String title, String location, String priority, String status, int version) {}

    private static final String FIELDS = "id, title, location, priority, status, version";
    private static final RowMapper<Order> MAPPER = (row, index) -> new Order(
        row.getInt("id"), row.getString("title"), row.getString("location"),
        row.getString("priority"), row.getString("status"), row.getInt("version"));

    private final JdbcTemplate db;

    OrdersController(JdbcTemplate db) {
        this.db = db;
    }

    @ExceptionHandler(DataAccessException.class)
    ResponseEntity<Void> unavailable(DataAccessException error) {
        System.getLogger("relay").log(System.Logger.Level.WARNING,
            "Database request failed ({0})", error.getClass().getSimpleName());
        return ResponseEntity.status(503).build();
    }

    @GetMapping("/live")
    String live() {
        return "ok";
    }

    @GetMapping("/ready")
    String ready() {
        db.query("SELECT " + FIELDS + " FROM work_orders LIMIT 0", MAPPER);
        return "ok";
    }

    @GetMapping("/orders")
    List<Order> orders() {
        return db.query("SELECT " + FIELDS + " FROM work_orders ORDER BY id DESC", MAPPER);
    }

    private static boolean valid(String value, int min, int max) {
        int length = value.codePointCount(0, value.length());
        return length >= min && length <= max && value.indexOf(0) == -1;
    }

    @PostMapping(path = "/orders", consumes = "application/json")
    ResponseEntity<Order> create(@RequestBody Map<String, Object> body) {
        if (!(body.get("title") instanceof String title)
                || !(body.get("location") instanceof String location)
                || !(body.get("priority") instanceof String priority)
                || !valid(title.strip(), 3, 120) || !valid(location.strip(), 1, 60)
                || !Set.of("High", "Medium", "Low").contains(priority)) {
            return ResponseEntity.badRequest().build();
        }
        Order order = db.queryForObject("""
            INSERT INTO work_orders (title, location, priority)
            VALUES (?, ?, ?) RETURNING
            """ + FIELDS, MAPPER, title.strip(), location.strip(), priority);
        return ResponseEntity.status(201).body(order);
    }

    @PostMapping(path = "/orders/{id}/advance", consumes = "application/json")
    ResponseEntity<Order> advance(@PathVariable int id, @RequestBody Map<String, Object> body) {
        if (!(body.get("version") instanceof Integer version) || version < 1) {
            return ResponseEntity.badRequest().build();
        }
        // The version check and transition must happen in one database statement.
        var result = db.query("""
            UPDATE work_orders
            SET status = CASE status WHEN 'New' THEN 'In progress'
                                     WHEN 'In progress' THEN 'Completed'
                                     ELSE 'New' END,
                version = version + 1
            WHERE id = ? AND version = ? RETURNING
            """ + FIELDS, MAPPER, id, version);
        if (!result.isEmpty()) return ResponseEntity.ok(result.getFirst());
        boolean exists = Boolean.TRUE.equals(db.queryForObject(
            "SELECT EXISTS (SELECT 1 FROM work_orders WHERE id = ?)", Boolean.class, id));
        return ResponseEntity.status(exists ? 409 : 404).build();
    }
}
