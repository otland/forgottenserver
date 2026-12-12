/* Preloaded into the server by run.sh --perf: prints memory use and CPU time per thread every five seconds. */
#define _GNU_SOURCE
#include <dirent.h>
#include <malloc.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static long status(const char *key)
{
	char line[256];
	long value = 0;
	FILE *file = fopen("/proc/self/status", "r");
	while (file && fgets(line, sizeof line, file))
		if (!strncmp(line, key, strlen(key)))
			value = atol(line + strlen(key));
	if (file)
		fclose(file);
	return value;
}

static void *run(void *unused)
{
	(void)unused;
	for (;;) {
		char out[8192], path[300];
		struct timespec now;
		struct mallinfo2 heap = mallinfo2();
		clock_gettime(CLOCK_MONOTONIC, &now);
		/* sizes in kB; heap is what the program has allocated, without free space inside the allocator */
		int used = snprintf(out, sizeof out, "PERF ms=%ld rss=%ld hwm=%ld heap=%zu free=%zu threads=",
		                    now.tv_sec * 1000 + now.tv_nsec / 1000000, status("VmRSS:"), status("VmHWM:"),
		                    (heap.uordblks + heap.hblkhd) / 1024, heap.fordblks / 1024);
		DIR *tasks = opendir("/proc/self/task");
		struct dirent *task;
		while (tasks && (task = readdir(tasks)) && used < (int)sizeof out - 64) {
			unsigned long long cpu;
			if (task->d_name[0] == '.')
				continue;
			snprintf(path, sizeof path, "/proc/self/task/%s/schedstat", task->d_name);
			FILE *file = fopen(path, "r");
			if (file && fscanf(file, "%llu", &cpu) == 1) /* microseconds on a CPU */
				used += snprintf(out + used, sizeof out - used, "%s:%llu,", task->d_name, cpu / 1000);
			if (file)
				fclose(file);
		}
		if (tasks)
			closedir(tasks);
		fprintf(stderr, "%s\n", out);
		sleep(5);
	}
	return NULL;
}

__attribute__((constructor)) static void start(void)
{
	pthread_t thread;
	pthread_create(&thread, NULL, run, NULL);
	pthread_detach(thread);
}
