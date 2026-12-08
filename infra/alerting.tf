# Task 7: alerting that does not depend on the VM.
#
# Prometheus and Alertmanager run ON the VM, so if the VM itself dies (hardware
# fault, kernel hang, out of memory, stopped) they die with it and nothing is
# emailed. This CloudWatch alarm watches the VM from outside, using the status
# checks AWS runs on every instance, and emails through SNS.
#
# Free tier: 10 alarms and 1,000 SNS email notifications a month; EC2 status
# check metrics are free.

resource "aws_sns_topic" "alerts" {
  name = "${var.project}-alerts"
  # Not encrypted with the AWS-managed aws/sns key: CloudWatch cannot publish
  # to a topic encrypted with that key (its key policy can't be changed to let
  # CloudWatch use it). Alarm emails hold no secrets.
}

# AWS emails a confirmation link to this address; nothing is delivered until
# it is clicked.
resource "aws_sns_topic_subscription" "alerts_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "instance_status_check" {
  alarm_name        = "${var.project}-web-status-check-failed"
  alarm_description = "The web VM failed an EC2 status check (or stopped reporting). Prometheus on the VM cannot alert on this."

  # StatusCheckFailed is 1 when either check fails: the system check (AWS
  # hardware/network) or the instance check (the OS: kernel panic, out of
  # memory, network misconfigured). Reported every minute at no cost.
  namespace   = "AWS/EC2"
  metric_name = "StatusCheckFailed"
  dimensions = {
    InstanceId = aws_instance.web.id
  }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2 # failing for 2 minutes in a row
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"

  # No data means the instance is stopped or gone: treat that as a failure.
  treat_missing_data = "breaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn] # also email when it recovers
}

# The alert address, for Alertmanager on the VM. Stored here rather than in
# the repo (which is public); monitoring.sh fills it into alertmanager.yml.
# Not a secret, so a plain String; the SMTP password is a SecureString
# created by hand, so it never enters Terraform state.
resource "aws_ssm_parameter" "alert_email" {
  name  = var.alert_email_parameter
  type  = "String"
  value = var.alert_email
}
