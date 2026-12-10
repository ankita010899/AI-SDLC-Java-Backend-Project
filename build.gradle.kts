import org.gradle.api.tasks.testing.logging.TestExceptionFormat
import org.gradle.api.tasks.testing.logging.TestLogEvent

plugins {
    java
    `jvm-test-suite`
    id("org.springframework.boot") version "3.4.3"
    id("io.spring.dependency-management") version "1.1.7"
}

group = "com.example"
version = "0.1.0-SNAPSHOT"

java {
    toolchain {
        languageVersion = JavaLanguageVersion.of(21)
    }
}

configurations {
    compileOnly {
        extendsFrom(configurations.annotationProcessor.get())
    }
}

repositories {
    mavenCentral()
}

extra["resilience4jVersion"] = "2.3.0"

dependencies {
    // Spring Boot Starters
    implementation("org.springframework.boot:spring-boot-starter-web")
    implementation("org.springframework.boot:spring-boot-starter-validation")
    implementation("org.springframework.boot:spring-boot-starter-data-jpa")
    implementation("org.springframework.boot:spring-boot-starter-actuator")
    implementation("org.springframework.kafka:spring-kafka")

    // Database & Migrations
    implementation("org.flywaydb:flyway-core")
    implementation("org.flywaydb:flyway-database-postgresql")
    runtimeOnly("org.postgresql:postgresql")

    // Resilience4j (Circuit Breakers & Timeouts per AGENTS.md)
    implementation("io.github.resilience4j:resilience4j-spring-boot3:${property("resilience4jVersion")}")

    // Compile-time Annotations
    compileOnly("org.projectlombok:lombok")
    annotationProcessor("org.projectlombok:lombok")
    annotationProcessor("org.springframework.boot:spring-boot-configuration-processor")
}

// Strict compiler warnings & parameter names preserved for Spring reflection
tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.compilerArgs.addAll(
        listOf(
            "-parameters",
            "-Xlint:unchecked",
            "-Xlint:deprecation"
        )
    )
}

// Both suites compile the same src/test/java tree (Stage 03 writes *Test.java and *IT.java side-by-side),
// so both need the full test classpath. Which classes RUN is decided by the include/exclude filters below.
val sharedTestDependencies = listOf(
    "org.springframework.boot:spring-boot-starter-test",
    "org.springframework.boot:spring-boot-testcontainers",
    "org.springframework.kafka:spring-kafka-test",
    "org.assertj:assertj-core",
    "org.mockito:mockito-junit-jupiter",
    "org.testcontainers:junit-jupiter",
    "org.testcontainers:postgresql",
    "org.testcontainers:kafka",
    "org.awaitility:awaitility"
)

testing {
    suites {
        // 1. Fast Unit Tests (*Test.java) — no Spring context or Docker containers
        getByName<JvmTestSuite>("test") {
            useJUnitJupiter()

            dependencies {
                sharedTestDependencies.forEach { implementation(it) }
            }

            targets {
                all {
                    testTask.configure {
                        include("**/*Test.class")
                        exclude("**/*IT.class")
                        failOnNoDiscoveredTests = false
                    }
                }
            }
        }

        // 2. Integration Tests (*IT.java) — real PostgreSQL & Kafka via Testcontainers
        register<JvmTestSuite>("integrationTest") {
            useJUnitJupiter()

            sources {
                java.srcDir("src/test/java")
                resources.srcDir("src/test/resources")
            }

            dependencies {
                implementation(project())
                sharedTestDependencies.forEach { implementation(it) }
            }

            targets {
                all {
                    testTask.configure {
                        include("**/*IT.class")
                        exclude("**/*Test.class")
                        shouldRunAfter("test")
                        failOnNoDiscoveredTests = false
                    }
                }
            }
        }
    }
}

// Ensure ./gradlew testClasses compiles both unit and integration test sources (Stage 03 compile check)
tasks.named("testClasses") {
    dependsOn("integrationTestClasses")
}

// Wire integrationTest directly into ./gradlew check (the Stage 04 & 05 build gate)
tasks.named("check") {
    dependsOn(testing.suites.named("integrationTest"))
}

// Detailed console output so Stage 04 & Stage 05 agents get exact failure stack traces
tasks.withType<Test>().configureEach {
    testLogging {
        events(TestLogEvent.PASSED, TestLogEvent.SKIPPED, TestLogEvent.FAILED)
        exceptionFormat = TestExceptionFormat.FULL
        showExceptions = true
        showCauses = true
        showStackTraces = true
    }
}
