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

testing {
    suites {
        // 1. Fast Unit Tests (*Test.java) — no Spring context or Docker containers
        val test by getting(JvmTestSuite::class) {
            useJUnitJupiter()

            dependencies {
                implementation("org.springframework.boot:spring-boot-starter-test")
                implementation("org.assertj:assertj-core")
                implementation("org.mockito:mockito-junit-jupiter")
            }

            targets {
                all {
                    testTask.configure {
                        include("**/*Test.class")
                        exclude("**/*IT.class")
                    }
                }
            }
        }

        // 2. Integration Tests (*IT.java) — real PostgreSQL & Kafka via Testcontainers
        val integrationTest by registering(JvmTestSuite::class) {
            useJUnitJupiter()

            // Reuse main source set (src/test/java) so Stage 03 can place *Test.java and *IT.java side-by-side
            sources {
                java.srcDir("src/test/java")
                resources.srcDir("src/test/resources")
            }

            dependencies {
                implementation(project())
                implementation("org.springframework.boot:spring-boot-starter-test")
                implementation("org.springframework.boot:spring-boot-testcontainers")
                implementation("org.springframework.kafka:spring-kafka-test")
                implementation("org.testcontainers:junit-jupiter")
                implementation("org.testcontainers:postgresql")
                implementation("org.testcontainers:kafka")
                implementation("org.awaitility:awaitility")
            }

            targets {
                all {
                    testTask.configure {
                        include("**/*IT.class")
                        exclude("**/*Test.class")
                        shouldRunAfter(test)
                    }
                }
            }
        }
    }
}

// Ensure ./gradlew testClasses compiles both unit and integration test dependencies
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